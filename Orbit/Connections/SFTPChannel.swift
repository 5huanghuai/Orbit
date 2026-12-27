import Foundation
import NIOCore
import NIOSSH

extension ByteBuffer {
    mutating func put(_ string: String) { put(Data(string.utf8)) }
    mutating func put(_ bytes: Data) { writeInteger(UInt32(bytes.count)); writeBytes(bytes) }
    mutating func number<T: FixedWidthInteger>() throws -> T {
        guard let value: T = readInteger() else { throw FileIssue.invalid }
        return value
    }
    mutating func blob(max: Int) throws -> Data {
        let length: UInt32 = try number()
        guard length <= max, let data = readBytes(length: Int(length)) else { throw FileIssue.invalid }
        return Data(data)
    }
    mutating func text(max: Int) throws -> String {
        guard let value = String(data: try blob(max: max), encoding: .utf8), !value.utf8.contains(0)
        else { throw FileIssue.invalidName }
        return value
    }
    mutating func attributes(for name: String) throws -> RemoteItem {
        let flags: UInt32 = try number()
        guard flags & ~0x8000000f == 0 else { throw FileIssue.invalid }
        let size: UInt64? = flags & 1 != 0 ? try number() : nil
        if flags & 2 != 0 { let _: UInt64 = try number() }
        let mode: UInt32 = flags & 4 != 0 ? try number() : 0
        var modified: Date?
        if flags & 8 != 0 {
            let _: UInt32 = try number()
            let time: UInt32 = try number()
            modified = Date(timeIntervalSince1970: TimeInterval(time))
        }
        if flags & 0x80000000 != 0 {
            let count: UInt32 = try number()
            guard count <= 128 else { throw FileIssue.invalid }
            for _ in 0..<count { _ = try blob(max: 65_536); _ = try blob(max: 65_536) }
        }
        let kind: RemoteItem.Kind = switch mode & 0xf000 {
        case 0x4000: .folder
        case 0x8000: .file
        case 0xa000: .link
        default: .other
        }
        return RemoteItem(name: name, kind: kind, size: size, modified: modified)
    }
}

/// The channel event loop owns all SFTP decoder and promise state.
final class FileChannel: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData
    private let loop: EventLoop
    private let handshake: EventLoopPromise<Void>
    private var ready = false
    private var ended = false
    private var channel: Channel?
    private var input = ByteBuffer()
    private var next: UInt32 = 0
    private var pending = [UInt32: EventLoopPromise<ByteBuffer>]()
    private static let limit = 1024 * 1024

    init(loop: EventLoop) {
        self.loop = loop
        handshake = loop.makePromise(of: Void.self)
    }

    func start(_ parent: Channel) async throws {
        loop.execute {
            self.deadline(self.handshake.futureResult)
            do {
                let ssh = try parent.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                let promise = self.loop.makePromise(of: Channel.self)
                promise.futureResult.whenFailure { _ in self.end(.unavailable) }
                ssh.createChannel(promise, channelType: .session) { child, _ in
                    child.eventLoop.makeCompletedFuture {
                        guard !self.ended else { throw FileIssue.unavailable }
                        try child.pipeline.syncOperations.addHandler(self)
                    }
                }
            } catch { self.end(.unavailable) }
        }
        try await handshake.futureResult.get()
    }

    private func deadline<T>(_ future: EventLoopFuture<T>) {
        let timer = loop.scheduleTask(in: .seconds(25)) { self.end(.timeout) }
        future.whenComplete { _ in timer.cancel() }
    }

    func channelActive(context: ChannelHandlerContext) {
        guard !ended else { context.close(promise: nil); return }
        channel = context.channel
        context.triggerUserOutboundEvent(SSHChannelRequestEvent.SubsystemRequest(subsystem: "sftp", wantReply: true), promise: nil)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent where !ready:
            var initPacket = ByteBuffer()
            initPacket.writeInteger(UInt32(5))
            initPacket.writeInteger(UInt8(1))
            initPacket.writeInteger(UInt32(3))
            send(initPacket)
        case is ChannelFailureEvent, is SSHChannelRequestEvent.ExitStatus, is SSHChannelRequestEvent.ExitSignal:
            end(.unavailable)
        default: break
        }
    }

    private func send(_ buffer: ByteBuffer) {
        let message = SSHChannelData(type: .channel, data: .byteBuffer(buffer))
        channel?.writeAndFlush(message).whenFailure { _ in self.end(.unavailable) }
    }

    func request(_ type: UInt8, body: ByteBuffer) async throws -> ByteBuffer {
        let response = loop.makePromise(of: ByteBuffer.self)
        loop.execute {
            guard self.ready, !self.ended, self.pending.count < 32, body.readableBytes <= Self.limit else {
                response.fail(FileIssue.unavailable)
                return
            }
            self.next &+= 1
            self.pending[self.next] = response
            self.deadline(response.futureResult)
            var packet = ByteBuffer()
            packet.writeInteger(UInt32(body.readableBytes + 5))
            packet.writeInteger(type)
            packet.writeInteger(self.next)
            packet.writeImmutableBuffer(body)
            self.send(packet)
        }
        return try await response.futureResult.get()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        guard !ended, message.type == .channel, case .byteBuffer(var bytes) = message.data else { return }
        input.writeBuffer(&bytes)
        while let length: UInt32 = input.getInteger(at: input.readerIndex) {
            guard length >= 5, length <= Self.limit else { end(.invalid); return }
            guard input.readableBytes >= Int(length) + 4 else { break }
            input.moveReaderIndex(forwardBy: 4)
            guard var frame = input.readSlice(length: Int(length)),
                  let type: UInt8 = frame.readInteger(), let identifier: UInt32 = frame.readInteger()
            else { end(.invalid); return }
            if !ready {
                guard type == 2, identifier == 3 else { end(.unavailable); return }
                ready = true
                handshake.succeed(())
            } else {
                guard let promise = pending.removeValue(forKey: identifier) else { end(.invalid); return }
                var result = ByteBuffer()
                result.writeInteger(type)
                result.writeBuffer(&frame)
                promise.succeed(result)
            }
        }
        input.discardReadBytes()
    }

    func channelInactive(context: ChannelHandlerContext) { end(.unavailable) }
    func errorCaught(context: ChannelHandlerContext, error: Error) { end(.unavailable) }
    func close() { loop.execute { self.end(.unavailable) } }
    private func end(_ reason: FileIssue) {
        guard !ended else { return }
        ended = true
        if !ready { handshake.fail(reason) }
        for promise in pending.values { promise.fail(reason) }
        pending.removeAll()
        channel?.close(promise: nil)
        channel = nil
    }
}

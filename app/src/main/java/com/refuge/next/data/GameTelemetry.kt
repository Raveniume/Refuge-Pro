package com.refuge.next.data

import com.google.protobuf.CodedInputStream
import com.google.protobuf.CodedOutputStream
import io.grpc.*
import io.grpc.okhttp.OkHttpChannelBuilder
import io.grpc.stub.ClientCalls
import io.grpc.stub.MetadataUtils
import io.grpc.stub.StreamObserver
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.util.concurrent.TimeUnit

// Field numbers and units follow cig-oss/starcitizen-sdk sc-5.0.4.
// Decode the small dashboard subset, ignoring fields added in later releases.
internal object TelemetryFrame {
    private class Message(bytes: ByteArray) {
        val fields = mutableMapOf<Int,MutableList<Any>>()
        init {
            val input = CodedInputStream.newInstance(bytes)
            while (!input.isAtEnd) {
                val tag = input.readTag()
                val value: Any = when (tag and 7) {
                    0 -> input.readInt64()
                    1 -> input.readDouble()
                    2 -> input.readByteArray()
                    5 -> input.readFloat().toDouble()
                    else -> { if (!input.skipField(tag)) break; continue }
                }
                fields.getOrPut(tag ushr 3) { mutableListOf() }.add(value)
            }
        }
        fun child(key: Int) = (fields[key]?.lastOrNull() as? ByteArray)?.let(::Message)
        fun text(key: Int) = (fields[key]?.lastOrNull() as? ByteArray)?.toString(Charsets.UTF_8)?.take(112)
        fun number(key: Int) = (fields[key]?.lastOrNull() as? Number)?.toDouble()?.takeIf { it.isFinite() }
        fun gauge(key: Int): Double? {
            val meter = child(key) ?: return null
            val max = meter.number(2)?.takeIf { it > 0 } ?: return null
            return ((meter.number(1) ?: 0.0) / max).coerceIn(0.0,1.0)
        }
    }
    fun decode(bytes: ByteArray): Map<String,Any?> {
        val frame = Message(bytes)
        require(frame.child(1) != null || frame.child(9) != null)
        val actor = frame.child(6)
        val person = actor?.child(1)
        val location = actor?.child(2)?.child(6)
        val vehicle = frame.child(3)?.child(2)
        val flight = vehicle?.child(8)?.child(3)
        val debug = frame.child(9)?.child(5)
        val travel = vehicle?.child(13)
        return mapOf(
            "sequence" to frame.child(1)?.number(1)?.toLong(),
            "ship" to (vehicle?.text(1) ?: vehicle?.text(2)), "actor" to (actor != null),
            "speed" to flight?.let { it.number(1) ?: 0.0 }, "altitude" to flight?.number(6),
            "g" to flight?.child(4)?.number(1), "hydrogen" to flight?.let { it.number(2) ?: 0.0 },
            "quantum" to flight?.number(3), "boost" to flight?.child(5)?.number(3),
            "shield" to vehicle?.child(10)?.let { it.number(1) ?: 0.0 }, "hull" to vehicle?.number(11),
            "destination" to travel?.child(4)?.text(2), "eta" to travel?.number(5),
            "health" to person?.gauge(1), "oxygen" to person?.gauge(2), "food" to person?.gauge(3),
            "water" to person?.gauge(4), "bpm" to person?.number(7),
            "location" to location?.fields?.get(1)?.filterIsInstance<ByteArray>()?.take(8)
                ?.mapNotNull { Message(it).text(2) }?.joinToString(" / "),
            "fps" to debug?.number(1), "ping" to debug?.child(7)?.number(1),
            "server" to debug?.child(8)?.number(1)
        ).filterValues { it != null }
    }
    fun actions(bytes: ByteArray) = Message(bytes).fields[1]?.filterIsInstance<ByteArray>().orEmpty()
        .mapNotNull { Message(it).text(1) }.filter { it.matches(Regex("[A-Za-z0-9_]+")) }.distinct().take(512)
    fun action(name: String): ByteArray {
        val body = ByteArrayOutputStream()
        CodedOutputStream.newInstance(body).apply { writeString(1,name); flush() }
        return body.toByteArray()
    }
    fun status(bytes: ByteArray) = Message(bytes).number(1)?.toInt() ?: 0
}

internal fun privateGameAddress(host: String): Boolean {
    val parts = host.split('.')
    if (parts.size != 4 || parts.any { !it.matches(Regex("0|[1-9][0-9]{0,2}")) || it.toInt() > 255 }) return false
    val (a,b) = parts.map { it.toInt() }
    return a == 10 || a == 192 && b == 168 || a == 172 && b in 16..31
}

private object WireBytes : MethodDescriptor.Marshaller<ByteArray> {
    override fun stream(value: ByteArray) = value.inputStream()
    override fun parse(stream: InputStream): ByteArray = stream.readBytes()
}

internal class GameTelemetry {
    private var channel: ManagedChannel? = null
    private var service: Channel? = null
    private var allowed = emptyList<String>()
    private var last = 0L
    private var view = mapOf<String,Any?>("state" to "off")
    private fun method(rpc: String, stream: Boolean = false) =
        MethodDescriptor.newBuilder<ByteArray,ByteArray>().setType(if (stream)
            MethodDescriptor.MethodType.SERVER_STREAMING else MethodDescriptor.MethodType.UNARY)
            .setFullMethodName("sc.game.telemetry.v1.GameTelemetryService/" + rpc)
            .setRequestMarshaller(WireBytes).setResponseMarshaller(WireBytes).build()
    private fun now() = System.nanoTime()/1000000L

    @Synchronized fun close(reason: String = "off") {
        val old = channel
        channel = null
        service = null
        allowed = emptyList()
        view = mapOf("state" to reason)
        old?.shutdownNow()
    }
    @Synchronized fun snapshot(): Map<String,Any?> {
        if (channel != null && now()-last > 10500L) close("timeout")
        return view
    }

    @Synchronized fun connect(host: String, phrase: String) {
        require(privateGameAddress(host) && phrase.matches(Regex("[ -~]{1,128}")) && phrase.isNotBlank()) { "请检查地址和遥测口令" }
        close()
        val transport = OkHttpChannelBuilder.forAddress(host,2942).usePlaintext().disableRetry()
            .proxyDetector { null }.maxInboundMessageSize(512*1024).build()
        channel = transport
        val metadata = Metadata().apply { put(Metadata.Key.of("authorization",Metadata.ASCII_STRING_MARSHALLER),"Bearer "+phrase) }
        val remote = ClientInterceptors.intercept(transport, MetadataUtils.newAttachHeadersInterceptor(metadata))
        service = remote
        view = mapOf("state" to "connecting")
        last = now()
        ClientCalls.asyncServerStreamingCall(remote.newCall(method("TelemetryStream",true),CallOptions.DEFAULT),
            byteArrayOf(),object: StreamObserver<ByteArray> {
                override fun onNext(value: ByteArray) = synchronized(this@GameTelemetry) {
                    if (channel !== transport || view["state"]=="live" && now()-last < 120) return@synchronized
                    try {
                        view = TelemetryFrame.decode(value) + ("state" to "live")
                        last = now()
                    } catch (_: Exception) { close("protocol") }
                }
                override fun onError(t: Throwable) = synchronized(this@GameTelemetry) {
                    if (channel === transport) close(when (Status.fromThrowable(t).code) {
                        Status.Code.UNAUTHENTICATED, Status.Code.PERMISSION_DENIED -> "auth"
                        Status.Code.RESOURCE_EXHAUSTED -> "busy"
                        Status.Code.UNIMPLEMENTED -> "protocol"
                        else -> "unreachable"
                    })
                }
                override fun onCompleted() = synchronized(this@GameTelemetry) {
                    if (channel === transport) close("ended")
                }
            })
    }

    private fun unary(channel: Channel, name: String, request: ByteArray) = ClientCalls.blockingUnaryCall(
        channel,method(name),CallOptions.DEFAULT.withDeadlineAfter(4,TimeUnit.SECONDS),request)

    fun controls(): List<String> {
        val remote = synchronized(this) { check(view["state"]=="live"); checkNotNull(service) }
        val commands = TelemetryFrame.actions(unary(remote,"ListTriggerableActions",byteArrayOf()))
        synchronized(this) { check(service === remote); allowed = commands }
        return commands
    }
    fun trigger(name: String): Int {
        val remote = synchronized(this) { check(name in allowed && view["state"]=="live"); checkNotNull(service) }
        return TelemetryFrame.status(unary(remote,"TriggerGameAction",TelemetryFrame.action(name)))
    }
}

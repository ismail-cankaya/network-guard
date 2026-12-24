package io.networkguard.engine

import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Binder
import android.os.IBinder
import android.os.Parcel
import android.os.Process
import android.os.RemoteException

/**
 * Uzaktan kontrolün bağlandığı kanal (ADR-0021): Windows'taki satırlarla aynı JSON zarfı. Yalnız
 * aynı anahtarla imzalanmış uygulama kullanabilir.
 */
class BridgeService : Service() {
    private val listeners = mutableMapOf<IBinder, (String) -> Unit>()

    private val binder = object : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code != CALL && code != LISTEN) return super.onTransact(code, data, reply, flags)
            data.enforceInterface(DESCRIPTOR)
            val same = packageManager.checkSignatures(Process.myUid(), getCallingUid()) == PackageManager.SIGNATURE_MATCH
            if (!same) throw SecurityException("imza uyuşmuyor")
            if (code == CALL) {
                val line = data.createByteArray() ?: ByteArray(0)
                val answer = GuardApp.of(this@BridgeService).engine.handle(String(line)).toByteArray()
                reply?.writeNoException()
                reply?.writeByteArray(answer)
            } else {
                data.readStrongBinder()?.let(::listen)
                reply?.writeNoException()
            }
            return true
        }
    }

    override fun onBind(intent: Intent): IBinder = binder

    private fun listen(to: IBinder) = synchronized(listeners) {
        if (to in listeners) return
        val f = { line: String ->
            val p = Parcel.obtain()
            try {
                p.writeInterfaceToken(DESCRIPTOR)
                p.writeByteArray(line.toByteArray())
                to.transact(CALL, p, null, IBinder.FLAG_ONEWAY)
            } catch (_: RemoteException) {
                forget(to)
            } finally {
                p.recycle()
            }
            Unit
        }
        try {
            to.linkToDeath({ forget(to) }, 0)
        } catch (_: RemoteException) {
            return
        }
        listeners[to] = f
        GuardApp.of(this).listeners += f
    }

    private fun forget(to: IBinder) = synchronized(listeners) {
        listeners.remove(to)?.let { GuardApp.of(this).listeners -= it }
        Unit
    }

    override fun onDestroy() {
        synchronized(listeners) {
            listeners.values.forEach { GuardApp.of(this).listeners -= it }
            listeners.clear()
        }
        super.onDestroy()
    }

    private companion object {
        const val DESCRIPTOR = "io.networkguard.engine.Bridge"
        const val CALL = IBinder.FIRST_CALL_TRANSACTION
        const val LISTEN = IBinder.FIRST_CALL_TRANSACTION + 1
    }
}

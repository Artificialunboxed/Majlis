package sa.majlis.majlis

import android.Manifest.permission.*
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.bluetooth.le.*
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import io.flutter.plugin.common.MethodChannel

class Beacon(private val activity:Activity, private val channel:MethodChannel): ScanCallback(){
    private val uuid=ParcelUuid.fromString("6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
    private var pending:MethodChannel.Result?=null
    private val adapter get()=activity.getSystemService(BluetoothManager::class.java)?.adapter
    private var scanning=false
    init{
        channel.setMethodCallHandler{call,result->
            when(call.method){
                "permissions" -> {
                    val list=if(Build.VERSION.SDK_INT>=31) arrayOf(BLUETOOTH_CONNECT,BLUETOOTH_ADVERTISE,BLUETOOTH_SCAN) else arrayOf(ACCESS_FINE_LOCATION)
                    val missing=list.filter{activity.checkSelfPermission(it)!=PackageManager.PERMISSION_GRANTED}
                    if(missing.isEmpty()) result.success(true)
                    else if(pending==null){pending=result;activity.requestPermissions(missing.toTypedArray(),5182)}
                    else result.success(false)
                }
                "scan" -> try{
                    val scanner=adapter?.bluetoothLeScanner
                    scanner?.startScan(listOf(ScanFilter.Builder().setServiceUuid(uuid).build()),ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(),this)
                    scanning=scanner!=null
                    result.success(scanning)
                }catch(e:SecurityException){result.success(false)}
                "stop" -> {stop();result.success(true)}
                else -> result.notImplemented()
            }
        }
    }
    fun grant(r:IntArray){pending?.success(r.isNotEmpty()&&r.all{it==PackageManager.PERMISSION_GRANTED});pending=null}
    fun stop(){
        if(scanning) try{adapter?.bluetoothLeScanner?.stopScan(this)}catch(_:SecurityException){}
        scanning=false
    }
    override fun onScanResult(callbackType:Int,result:ScanResult){
        val record=result.scanRecord?:return
        val raw=record.getManufacturerSpecificData(65535)
        val value=if(raw!=null&&raw.size==4){
            val b=raw.map{it.toInt() and 255}
            "${b[0]*65536+b[1]*256+b[2]}-${b[3]}"
        }else record.deviceName?:return
        channel.invokeMethod("found",value)
    }
}

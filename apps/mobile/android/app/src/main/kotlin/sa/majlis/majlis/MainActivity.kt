package sa.majlis.majlis

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.video.LocalVideoTrack

class MainActivity : FlutterActivity() {
    private val effects=android.media.SoundPool.Builder().setMaxStreams(5)
        .setAudioAttributes(android.media.AudioAttributes.Builder().setUsage(android.media.AudioAttributes.USAGE_GAME).build()).build()
    private var beacon:Beacon?=null
    override fun onRequestPermissionsResult(code:Int,permissions:Array<out String>,grants:IntArray){
        super.onRequestPermissionsResult(code,permissions,grants)
        if(code==5182) beacon?.grant(grants)
    }
    override fun onDestroy(){effects.release();beacon?.stop();super.onDestroy()}
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val sounds=listOf("select","play","dice","marble","turn","win").associateWith { name ->
            assets.openFd("flutter_assets/assets/sounds/$name.wav").use { effects.load(it,1) }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger,"majlis/effects").setMethodCallHandler { call,result ->
            val level=if(call.arguments==true) 0.15f else 0.60f
            sounds[call.method]?.let { effects.play(it,level,level,1,0,1f) }
            result.success(null)
        }
        beacon=Beacon(this,MethodChannel(engine.dartExecutor.binaryMessenger,"majlis/ble"))
        MethodChannel(engine.dartExecutor.binaryMessenger,"majlis/privacy").setMethodCallHandler { call,result ->
            if (call.method != "blur") { result.notImplemented(); return@setMethodCallHandler }
            val track=FlutterWebRTCPlugin.sharedSingleton?.getLocalTrack(call.arguments as String) as? LocalVideoTrack
            if (track==null) result.success(false)
            else { track.addProcessor(MajlisVideoProcessor()); result.success(true) }
        }
    }
}

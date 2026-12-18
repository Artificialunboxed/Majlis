package sa.majlis.majlis

import android.opengl.GLES20.*
import org.webrtc.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import com.cloudwebrtc.webrtc.video.LocalVideoTrack

// Always replace the captured buffer. A failed render yields a black frame.
class MajlisVideoProcessor : LocalVideoTrack.ExternalVideoFrameProcessing {
    companion object {
        private val worker = java.util.concurrent.Executors.newSingleThreadExecutor()
        private val gpu by lazy { Gaussian() }
    }
    override fun onFrame(frame: VideoFrame): VideoFrame {
        val w=frame.buffer.width
        val h=frame.buffer.height
        val output=JavaI420Buffer.allocate(w,h)
        val source=frame.buffer.toI420()
        try {
            requireNotNull(source)
            worker.submit {
                gpu.render(source.dataY,source.strideY,output.dataY,w,h,1f)
                gpu.render(source.dataU,source.strideU,output.dataU,(w+1)/2,(h+1)/2,0.5f)
                gpu.render(source.dataV,source.strideV,output.dataV,(w+1)/2,(h+1)/2,0.5f)
            }.get()
        } catch (_: Exception) {
            for ((plane,value) in listOf(output.dataY to 16,output.dataU to 128,output.dataV to 128))
                for (i in 0 until plane.capacity()) plane.put(i,value.toByte())
        } finally { source?.release() }
        return VideoFrame(output,frame.rotation,frame.timestampNs)
    }
}

private class Gaussian {
    private val egl=EglBase.create(null,EglBase.CONFIG_PIXEL_BUFFER)
    private val program:Int
    private val tex=IntArray(3)
    private val fbo=IntArray(1)
    private val quad=ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder()).asFloatBuffer()
        .put(floatArrayOf(-1f,-1f,1f,-1f,-1f,1f,1f,1f)).apply { rewind() }
    private var pixels=ByteBuffer.allocateDirect(0)
    init {
        egl.createDummyPbufferSurface()
        egl.makeCurrent()
        val shader=GlShader("attribute vec2 a; varying vec2 uv; void main(){uv=a*.5+.5;gl_Position=vec4(a,0.,1.);}",
            """precision highp float;
            varying vec2 uv;
            uniform sampler2D image;
            uniform vec2 stepSize;
            void main(){
              float sum=0., weights=0.;
              for(int i=-9;i<=9;i++){
                float x=float(i);
                float k=exp(-x*x/18.);
                sum+=texture2D(image,uv+stepSize*x).r*k;
                weights+=k;
              }
              gl_FragColor=vec4(vec3(sum/weights),1.);
            }""")
        shader.useProgram()
        shader.setVertexAttribArray("a",2,quad)
        program=shader.getUniformLocation("stepSize")
        glGenTextures(3,tex,0)
        glGenFramebuffers(1,fbo,0)
        glBindFramebuffer(GL_FRAMEBUFFER,fbo[0])
        glPixelStorei(GL_UNPACK_ALIGNMENT,1)
        for (t in tex) {
            glBindTexture(GL_TEXTURE_2D,t)
            for (param in listOf(GL_TEXTURE_MIN_FILTER,GL_TEXTURE_MAG_FILTER)) glTexParameteri(GL_TEXTURE_2D,param,GL_LINEAR)
            for (param in listOf(GL_TEXTURE_WRAP_S,GL_TEXTURE_WRAP_T)) glTexParameteri(GL_TEXTURE_2D,param,GL_CLAMP_TO_EDGE)
        }
    }
    fun render(src:ByteBuffer,stride:Int,dst:ByteBuffer,w:Int,h:Int,scale:Float){
        if (pixels.capacity()<w*h*4) pixels=ByteBuffer.allocateDirect(w*h*4)
        pixels.clear()
        for (y in 0 until h) {
            val row=src.duplicate()
            row.position(y*stride);row.limit(y*stride+w)
            pixels.put(row)
        }
        pixels.rewind()
        glViewport(0,0,w,h)
        glBindTexture(GL_TEXTURE_2D,tex[0])
        glTexImage2D(GL_TEXTURE_2D,0,GL_LUMINANCE,w,h,0,GL_LUMINANCE,GL_UNSIGNED_BYTE,pixels)
        for (i in 1..2) {
            glBindTexture(GL_TEXTURE_2D,tex[i])
            glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,w,h,0,GL_RGBA,GL_UNSIGNED_BYTE,null)
            glFramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,tex[i],0)
            check(glCheckFramebufferStatus(GL_FRAMEBUFFER)==GL_FRAMEBUFFER_COMPLETE)
            glBindTexture(GL_TEXTURE_2D,tex[i-1])
            glUniform2f(program,if(i==1) 4f*scale/w else 0f,if(i==2) 4f*scale/h else 0f)
            glDrawArrays(GL_TRIANGLE_STRIP,0,4)
        }
        glReadPixels(0,0,w,h,GL_RGBA,GL_UNSIGNED_BYTE,pixels)
        check(glGetError()==GL_NO_ERROR)
        for (i in 0 until w*h) dst.put(i,pixels.get(i*4))
    }
}

"""Generate original, short mono game cues. No audio dependencies."""
from pathlib import Path
from math import exp, sin, tau
from random import Random
import struct,wave

rate=24000
out=Path(__file__).resolve().parents[1]/'apps/mobile/assets/sounds'
out.mkdir(parents=True,exist_ok=True)
rng=Random(45)
def cue(name,notes):
    data=[0.0]*int(rate*max(t+6*decay for t,f,decay,noise in notes))
    for start,f,decay,noise in notes:
        prev=0
        for i in range(int(6*decay*rate)):
            t=i/rate
            a=tau*f*t
            tone=.7*sin(a)+.22*sin(2.01*a)+.08*sin(3.02*a)
            x=rng.uniform(-1,1)
            value=(1-noise)*tone+noise*(x-prev)
            prev=x
            data[i+round(start*rate)]+=value*min(1,t*1100)*exp(-t/decay)
    gain=16000/max(map(abs,data))
    with wave.open(str(out/(name+'.wav')),'wb') as track:
        track.setparams((1,2,rate,0,'NONE',''))
        track.writeframes(struct.pack('<%dh'%len(data),*(round(x*gain) for x in data)))
cue('select',[(0,960,.012,.08)])
cue('play',[(0,200,.026,.95),(.045,145,.023,.42)])
cue('dice',[(i*.048,355+i*48,.017,.34) for i in range(5)])
cue('marble',[(0,730,.024,.1),(.035,1130,.021,.05)])
cue('turn',[(0,440,.05,.01),(.07,660,.06,.01)])
cue('win',[(i*.097,f,.12,.012) for i,f in enumerate([330,440,554.37,659.25,880])])

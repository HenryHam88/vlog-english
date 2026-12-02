"""Builds a ground-truth test clip: natural TTS sentences joined with random
pauses. Writes truth.wav (16 kHz mono) and truth.json ([{text,start,end}])."""
import asyncio, json, random, subprocess, sys, os, wave
import edge_tts

S = """Good morning, everyone, and welcome back to the channel.
Today I want to show you how I spend a quiet Sunday in the city.
First, we are going to walk down to the harbor and watch the boats come in.
The air is cold, but the sun is out, so it feels pretty nice.
I usually stop at the little cafe on the corner for a flat white.
The owner knows my name now, which is honestly the best part of living here.
Let me show you the view from the bridge before the crowds arrive.
There are fishermen along the railing, and they have been there since five in the morning.
One of them told me that the best catch always comes right after the rain.
Anyway, I bought some fresh bread and a jar of strawberry jam.
Do you ever feel like the small things make the whole week better?
For me, it is a warm cup of coffee and a long conversation with a friend.
After lunch we took the tram to the old market on the hill.
It was louder than I expected, and I could barely hear myself think.
But the food was amazing, so I really cannot complain.
We tried grilled corn, dumplings, and a strange purple ice cream.
I would not order the ice cream again, but I am glad I tried it.
Later in the afternoon, I sat in the park and wrote in my notebook.
Writing helps me slow down, and it reminds me what I actually care about.
If you are learning English, try keeping a short diary every day.
Even three sentences is enough to build a real habit over time.
Now the light is changing, and the whole street is turning gold.
I think this is my favorite moment of the entire day.
We walked home slowly, talking about nothing important at all.
Dinner was simple pasta with garlic, olive oil, and lots of black pepper.
I put on some quiet music and washed the dishes while the kitchen filled with steam.
Before bed, I made a list of three things I want to do next weekend.
Maybe a long bike ride, maybe a visit to the museum, maybe nothing at all.
Thanks so much for watching, and I will see you in the next video.
Please remember to like, subscribe, and tell me what you did this weekend.""".split("\n")
S = S + S[::-1]
random.seed(7)
out = sys.argv[1] if len(sys.argv) > 1 else "/tmp/truth"
os.makedirs(out, exist_ok=True)
SR = 16000

def noise(n):
    import array
    return array.array("h",[int(random.gauss(0,60)) for _ in range(n)]).tobytes()

async def synth(i, text):
    mp3 = f"{out}/s{i}.mp3"
    await edge_tts.Communicate(text, "en-US-AriaNeural").save(mp3)
    pcm = f"{out}/s{i}.raw"
    subprocess.run(["ffmpeg","-y","-v","error","-i",mp3,"-ac","1","-ar","16000","-f","s16le",pcm],check=True)
    import numpy as np
    x = np.frombuffer(open(pcm,"rb").read(), dtype=np.int16)
    loud = np.nonzero(np.abs(x) > 400)[0]   # trim TTS lead/tail padding so truth = real speech
    return x[max(0, loud[0]-160): loud[-1]+160].tobytes()

async def main():
    data = b""; truth = []
    t = 0.0
    lead = int(SR*0.6)*2
    data += noise(int(SR*0.6)); t = 0.6
    for i, text in enumerate(S):
        raw = await synth(i, text)
        dur = len(raw)/2/SR
        truth.append({"text": text, "start": round(t,3), "end": round(t+dur,3)})
        gap = random.uniform(0.35, 1.3)
        data += raw + noise(int(SR*gap))
        t += dur + gap
    with wave.open(f"{out}/truth.wav","wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(data)
    json.dump(truth, open(f"{out}/truth.json","w"), indent=1)
    subprocess.run(["ffmpeg","-y","-v","error","-i",f"{out}/truth.wav","-c:a","aac","-b:a","64k",f"{out}/truth.m4a"],check=True)
    print("duration", t, "sentences", len(truth))
asyncio.run(main())

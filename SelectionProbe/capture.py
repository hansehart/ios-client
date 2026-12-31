"""Screenshots or a video of the simulator while a test asks for them."""
import os, signal, subprocess, sys, time

device, output = sys.argv[1:]
simctl = ["xcrun", "simctl", "io", device]
wanted = lambda kind: os.path.exists(f"{output}/{kind}.wanted")


def running(kind, value):
    path = f"{output}/{kind}.running"
    open(path, "w").close() if value else os.remove(path)


while True:
    if wanted("screenshots"):
        running("screenshots", True)
        while wanted("screenshots"):
            subprocess.run(simctl + ["screenshot", "--type=jpeg", f"{output}/frames/{int(time.time() * 1000)}.jpg"], capture_output=True)
        running("screenshots", False)
    elif wanted("video"):
        recorder = subprocess.Popen(simctl + ["recordVideo", "--codec=h264", "--force", f"{output}/drag.mp4"], stderr=subprocess.PIPE, text=True,
                                    preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))
        for line in recorder.stderr:
            print(line, end="", flush=True)
            if "Recording started" in line:
                break
        running("video", True)
        while wanted("video"):
            time.sleep(0.1)
        recorder.send_signal(signal.SIGINT)
        recorder.wait()
        running("video", False)
    time.sleep(0.1)

import { useEffect, useRef, useState } from 'react';

type Props = {
  src: string;
  className?: string;
};

/** Max capture width in px — frames are downscaled to keep the buffer affordable. */
const MAX_WIDTH = 960;
/** Playback + capture rate of the boomerang loop. */
const FPS = 30;
/** Hard cap on buffered frames (~4s at 30fps) so long clips can't eat all the memory. */
const MAX_FRAMES = 120;

export default function BoomerangVideoBg({ src, className }: Props) {
  const videoRef = useRef<HTMLVideoElement>(null);
  const displayCanvasRef = useRef<HTMLCanvasElement>(null);
  const [framesReady, setFramesReady] = useState(false);
  const framesRef = useRef<HTMLCanvasElement[]>([]);

  useEffect(() => {
    const video = videoRef.current;
    if (!video) return;

    const frames: HTMLCanvasElement[] = [];
    let capturing = false;
    let disposed = false;
    let captureRaf = 0;
    let playRaf = 0;
    let width = 0;
    let height = 0;
    let lastCapturedTime = -1;

    const frameInterval = 1 / FPS;

    const paint = (frame: HTMLCanvasElement) => {
      const canvas = displayCanvasRef.current;
      const ctx = canvas?.getContext('2d');
      if (!canvas || !ctx) return;
      ctx.drawImage(frame, 0, 0, canvas.width, canvas.height);
    };

    const captureFrame = () => {
      const frame = document.createElement('canvas');
      frame.width = width;
      frame.height = height;
      const ctx = frame.getContext('2d');
      if (!ctx) return;
      ctx.drawImage(video, 0, 0, width, height);
      frames.push(frame);
      paint(frame);
    };

    const finishCapture = () => {
      if (!capturing) return;
      capturing = false;
      cancelAnimationFrame(captureRaf);
      video.pause();
      if (disposed) return;
      if (frames.length < 2) return; // fall back to the raw <video> loop
      framesRef.current = frames;
      setFramesReady(true);
      startPlayback();
    };

    // --- capture pass: one muted play-through, sampled at FPS -------------
    const captureLoop = () => {
      if (!capturing || disposed) return;

      if (lastCapturedTime < 0 || video.currentTime - lastCapturedTime >= frameInterval) {
        lastCapturedTime = video.currentTime;
        captureFrame();
      }

      const atEnd =
        video.ended ||
        (Number.isFinite(video.duration) && video.currentTime >= video.duration - frameInterval);

      if (frames.length >= MAX_FRAMES || atEnd) {
        finishCapture();
        return;
      }

      captureRaf = requestAnimationFrame(captureLoop);
    };

    // --- playback: ping-pong through the buffered frames -------------------
    const startPlayback = () => {
      const frameMs = 1000 / FPS;
      let index = 0;
      let direction = 1;
      let last = performance.now();
      let accumulator = 0;

      const tick = (now: number) => {
        if (disposed) return;
        playRaf = requestAnimationFrame(tick);

        accumulator += now - last;
        last = now;
        if (accumulator < frameMs) return;
        accumulator %= frameMs;

        index += direction;
        if (index >= frames.length - 1) {
          index = frames.length - 1;
          direction = -1;
        } else if (index <= 0) {
          index = 0;
          direction = 1;
        }
        paint(frames[index]);
      };

      playRaf = requestAnimationFrame(tick);
    };

    const onLoadedData = () => {
      if (disposed || capturing || framesRef.current.length) return;
      if (!video.videoWidth || !video.videoHeight) return;

      const scale = Math.min(1, MAX_WIDTH / video.videoWidth);
      width = Math.round(video.videoWidth * scale);
      height = Math.round(video.videoHeight * scale);

      const canvas = displayCanvasRef.current;
      if (canvas) {
        canvas.width = width;
        canvas.height = height;
      }

      capturing = true;
      lastCapturedTime = -1;
      video
        .play()
        .then(() => {
          captureRaf = requestAnimationFrame(captureLoop);
        })
        .catch(() => {
          // Autoplay blocked — leave the <video> element looping on its own.
          capturing = false;
        });
    };

    const onEnded = () => finishCapture();

    video.addEventListener('loadeddata', onLoadedData);
    video.addEventListener('ended', onEnded);
    if (video.readyState >= 2) onLoadedData();

    return () => {
      disposed = true;
      capturing = false;
      cancelAnimationFrame(captureRaf);
      cancelAnimationFrame(playRaf);
      video.removeEventListener('loadeddata', onLoadedData);
      video.removeEventListener('ended', onEnded);
      video.pause();
      framesRef.current = [];
      frames.length = 0;
    };
  }, [src]);

  return (
    <div className={className}>
      <video
        ref={videoRef}
        src={src}
        muted
        playsInline
        loop={!framesReady}
        preload="auto"
        className={`absolute inset-0 h-full w-full object-cover transition-opacity duration-500 ${
          framesReady ? 'opacity-0' : 'opacity-100'
        }`}
      />
      <canvas
        ref={displayCanvasRef}
        className={`absolute inset-0 h-full w-full object-cover transition-opacity duration-500 ${
          framesReady ? 'opacity-100' : 'opacity-0'
        }`}
      />
    </div>
  );
}

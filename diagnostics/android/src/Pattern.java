package com.chenyifan.harmonyplay.probe;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;

/** This view intentionally has no transport and no external input path. */
final class Pattern extends View {
    private static final int[] COLORS = {0xffffffff, 0xffffff00, 0xff00ffff, 0xff00ff00,
            0xffff00ff, 0xffff0000, 0xff0000ff, 0xff151d29};
    private final Paint pen = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Runnable drawn;
    private final Runnable touched;
    private int frames, startFrames;
    private long start;
    private boolean ticking;
    private String fps = "…", point = "点按彩条";
    private float scale;

    Pattern(Context c, Runnable drawn, Runnable touched) {
        super(c);
        this.drawn = drawn;
        this.touched = touched;
        setClickable(true);
        setContentDescription("本机彩条，轻点显示本地触摸坐标");
    }

    void setTicking(boolean on) {
        ticking = on;
        start = SystemClock.elapsedRealtime();
        startFrames = frames;
        fps = "…";
        if (on) postInvalidateOnAnimation();
    }

    @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) {
        scale = Math.min(w / 340f, h / 150f);
        pen.setTextSize(scale * 16);
    }

    @Override protected void onDraw(Canvas c) {
        int w = getWidth(), h = getHeight();
        c.drawColor(0xff151d29);
        for (int i = 0; i < 8; ++i) {
            pen.setColor(COLORS[i]);
            c.drawRect(w*i/8, 0, w*(i+1)/8, h*0.56f, pen);
        }
        long now = SystemClock.elapsedRealtime();
        if (++frames == 1) post(drawn);
        if (now - start >= 1000) {
            fps = String.valueOf(Math.round((frames - startFrames) * 1000.0 / (now - start)));
            start = now;
            startFrames = frames;
        }
        pen.setColor(0xffffffff);
        c.drawText("本机 #" + frames + "   " + fps + " FPS", 10*scale, h-38*scale, pen);
        c.drawText("未连接车机   " + point, 10*scale, h-11*scale, pen);
        if (ticking && isShown()) postInvalidateOnAnimation();
    }

    @Override public boolean onTouchEvent(MotionEvent e) {
        if (e.getActionMasked() == MotionEvent.ACTION_UP) {
            point = "x=" + Math.round(e.getX()) + "  y=" + Math.round(e.getY());
            touched.run();
            invalidate();
            performClick();
        }
        return true;
    }
    @Override public boolean performClick() { super.performClick(); return true; }
}

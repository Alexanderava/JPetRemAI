/*
 * Decompiled with CFR 0.152.
 */
package com.group_finity.mascot;

import com.group_finity.mascot.Main;
import com.group_finity.mascot.Mascot;
import com.group_finity.mascot.NativeFactory;
import com.group_finity.mascot.ScriptableManager;
import com.group_finity.mascot.Tr;
import com.group_finity.mascot.config.Configuration;
import com.group_finity.mascot.exception.BehaviorInstantiationException;
import com.group_finity.mascot.exception.CantBeAliveException;
import java.awt.Point;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.logging.Level;
import java.util.logging.Logger;

public class Manager
implements ScriptableManager {
    private static final Logger log = Logger.getLogger(Manager.class.getName());
    public static final int TICK_INTERVAL = 40;
    /** 当前活跃实例，供 act 命令定位真实运行的宠物列表 */
    public static volatile Manager LIVE;
    /** 所有被 add 过的角色（弱引用），用于 LIVE.mascots 为空时兜底 */
    public static final java.util.Map<Mascot, Boolean> ALL_ADDED =
            java.util.Collections.synchronizedMap(new java.util.WeakHashMap<Mascot, Boolean>());
    private final List<Mascot> mascots = new ArrayList<Mascot>();
    private final Set<Mascot> added = new LinkedHashSet<Mascot>();
    private final Set<Mascot> removed = new LinkedHashSet<Mascot>();
    private boolean exitOnLastRemoved = true;
    private Thread thread;

    public Manager() {
        LIVE = this;
        try {
            java.io.FileWriter w = new java.io.FileWriter("/tmp/jpet_probe.log", true);
            w.write("ctor " + System.identityHashCode(this) + " cls=" + System.identityHashCode(Manager.class)
                    + " loader=" + Manager.class.getClassLoader() + "\n");
            w.close();
        } catch (Throwable ignored) {
        }
        // 原版此处有一个只负责 sleep 的匿名守护线程，无实际作用；
        // CFR 反编译后带不可达 break，这里用等价干净实现替代。
        Thread keeper = new Thread(() -> {
            while (!Thread.currentThread().isInterrupted()) {
                try {
                    Thread.sleep(Integer.MAX_VALUE);
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                }
            }
        }, "manager-keeper");
        keeper.setDaemon(true);
        keeper.start();
    }

    public void start() {
        if (this.thread != null && this.thread.isAlive()) {
            return;
        }
        NativeFactory.getInstance().getEnvironment().init();
        this.thread = new Thread(() -> {
            long prev = System.nanoTime() / 1000000L;
            try {
                while (true) {
                    long cur;
                    if ((cur = System.nanoTime() / 1000000L) - prev >= 40L) {
                        prev = cur > prev + 80L ? cur : (prev += 40L);
                    } else {
                        Thread.sleep(1L, 0);
                        continue;
                    }
                    this.tick();
                }
            }
            catch (InterruptedException interruptedException) {
                return;
            }
        });
        this.thread.setDaemon(false);
        this.thread.start();
    }

    public void stop() {
        if (this.thread == null || !this.thread.isAlive()) {
            return;
        }
        this.thread.interrupt();
        try {
            this.thread.join();
        }
        catch (InterruptedException interruptedException) {
            // empty catch block
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    private void tick() {
        NativeFactory.getInstance().getEnvironment().tick();
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            for (Mascot mascot : this.getAdded()) {
                this.getMascots().add(mascot);
            }
            this.getAdded().clear();
            for (Mascot mascot : this.getRemoved()) {
                this.getMascots().remove(mascot);
            }
            this.getRemoved().clear();
            for (Mascot mascot : this.getMascots()) {
                mascot.tick();
            }
            for (Mascot mascot : this.getMascots()) {
                mascot.apply();
            }
            if (this.isExitOnLastRemoved() && this.getMascots().isEmpty()) {
                System.exit(0);
            }
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void add(Mascot mascot) {
        Set<Mascot> set = this.getAdded();
        synchronized (set) {
            this.getAdded().add(mascot);
            this.getRemoved().remove(mascot);
        }
        mascot.setManager(this);
        LIVE = this;
        ALL_ADDED.put(mascot, Boolean.TRUE);
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void remove(Mascot mascot) {
        Set<Mascot> set = this.getAdded();
        synchronized (set) {
            this.getAdded().remove(mascot);
            this.getRemoved().add(mascot);
        }
        mascot.setManager(null);
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void setBehaviorAll(String name) {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            for (Mascot mascot : this.getMascots()) {
                try {
                    Configuration conf = Main.getInstance().getConfiguration(mascot.getImageSet());
                    mascot.setBehavior(conf.buildBehavior(conf.getSchema().getString(name)));
                }
                catch (BehaviorInstantiationException e) {
                    log.log(Level.SEVERE, "Failed to initialize the following actions", e);
                    Main.showError(Tr.tr("FailedSetBehaviourErrorMessage") + "\n" + e.getMessage() + "\n" + Tr.tr("SeeLogForDetails"));
                    mascot.dispose();
                }
                catch (CantBeAliveException e) {
                    log.log(Level.SEVERE, "Fatal Error", e);
                    Main.showError(Tr.tr("FailedSetBehaviourErrorMessage") + "\n" + e.getMessage() + "\n" + Tr.tr("SeeLogForDetails"));
                    mascot.dispose();
                }
            }
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void setBehaviorAll(Configuration configuration, String name, String imageSet) {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            for (Mascot mascot : this.getMascots()) {
                try {
                    if (!mascot.getImageSet().equals(imageSet)) continue;
                    mascot.setBehavior(configuration.buildBehavior(configuration.getSchema().getString(name)));
                }
                catch (BehaviorInstantiationException e) {
                    log.log(Level.SEVERE, "Failed to initialize the following actions", e);
                    Main.showError(Tr.tr("FailedSetBehaviourErrorMessage") + "\n" + e.getMessage() + "\n" + Tr.tr("SeeLogForDetails"));
                    mascot.dispose();
                }
                catch (CantBeAliveException e) {
                    log.log(Level.SEVERE, "Fatal Error", e);
                    Main.showError(Tr.tr("FailedSetBehaviourErrorMessage") + "\n" + e.getMessage() + "\n" + Tr.tr("SeeLogForDetails"));
                    mascot.dispose();
                }
            }
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void remainOne() {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            int totalMascots = this.getMascots().size();
            for (int i = totalMascots - 1; i > 0; --i) {
                this.getMascots().get(i).dispose();
            }
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void remainOne(Mascot mascot) {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            int totalMascots = this.getMascots().size();
            for (int i = totalMascots - 1; i >= 0; --i) {
                if (this.getMascots().get(i).equals(mascot)) continue;
                this.getMascots().get(i).dispose();
            }
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void remainOne(String imageSet) {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            int totalMascots = this.getMascots().size();
            boolean isFirst = true;
            for (int i = totalMascots - 1; i >= 0; --i) {
                Mascot m = this.getMascots().get(i);
                if (m.getImageSet().equals(imageSet) && isFirst) {
                    isFirst = false;
                    continue;
                }
                if (!m.getImageSet().equals(imageSet) || isFirst) continue;
                m.dispose();
            }
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void remainNone(String imageSet) {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            int totalMascots = this.getMascots().size();
            for (int i = totalMascots - 1; i >= 0; --i) {
                Mascot m = this.getMascots().get(i);
                if (!m.getImageSet().equals(imageSet)) continue;
                m.dispose();
            }
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    @Override
    public int getCount(String imageSet) {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            if (imageSet == null) {
                return this.getMascots().size();
            }
            int count = 0;
            for (Mascot m : this.getMascots()) {
                if (!m.getImageSet().equals(imageSet)) continue;
                ++count;
            }
            return count;
        }
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    @Override
    public WeakReference<Mascot> getMascotWithAffordance(String affordance) {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            for (Mascot mascot : this.getMascots()) {
                if (!mascot.getAffordances().contains(affordance)) continue;
                return new WeakReference<Mascot>(mascot);
            }
        }
        return null;
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    @Override
    public boolean hasOverlappingMascotsAtPoint(Point anchor) {
        int count = 0;
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            for (Mascot mascot : this.getMascots()) {
                if (!mascot.getAnchor().equals(anchor) || ++count <= 1) continue;
                return true;
            }
        }
        return false;
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    public void disposeAll() {
        List<Mascot> list = this.getMascots();
        synchronized (list) {
            for (int i = this.getMascots().size() - 1; i >= 0; --i) {
                this.getMascots().get(i).dispose();
            }
        }
    }

    public boolean isExitOnLastRemoved() {
        return this.exitOnLastRemoved;
    }

    public void setExitOnLastRemoved(boolean exitOnLastRemoved) {
        this.exitOnLastRemoved = exitOnLastRemoved;
    }

    private List<Mascot> getMascots() {
        return this.mascots;
    }

    private Set<Mascot> getAdded() {
        return this.added;
    }

    private Set<Mascot> getRemoved() {
        return this.removed;
    }

    /** 拿当前真实存活的角色列表：优先 LIVE 的 mascots，为空时用 add 过的弱引用集合 */
    public static List<Mascot> liveMascots() {
        Manager manager = LIVE;
        if (manager != null) {
            List<Mascot> list = manager.getMascots();
            synchronized (list) {
                if (!list.isEmpty()) return new ArrayList<Mascot>(list);
            }
        }
        synchronized (ALL_ADDED) {
            return new ArrayList<Mascot>(ALL_ADDED.keySet());
        }
    }

    /** 让所有角色立刻切到指定行为（行为名取自 behaviors.xml） */
    public static int applyBehaviorAll(String behaviourName) {
        List<Mascot> live = liveMascots();
        if (live.isEmpty()) return -1;
        int done = 0;
        for (Mascot mascot : live) {
            try {
                Configuration conf = Main.getInstance().getConfiguration(mascot.getImageSet());
                mascot.setBehavior(conf.buildBehavior(behaviourName, mascot));
                done++;
            } catch (Exception ignored) {
            }
        }
        return done;
    }

    /** 诊断信息 */
    public static String diagInfo() {
        Manager manager = LIVE;
        int live = manager == null ? -1 : manager.getMascots().size();
        int reg;
        synchronized (ALL_ADDED) {
            reg = ALL_ADDED.size();
        }
        StringBuilder sb = new StringBuilder();
        sb.append("LIVE=").append(manager == null ? "null" : String.valueOf(System.identityHashCode(manager)));
        sb.append(",mascots=").append(live);
        sb.append(",registry=").append(reg);
        sb.append(",cls=").append(System.identityHashCode(Manager.class));
        sb.append(",loader=").append(Manager.class.getClassLoader());
        // 反射看 Main 持有的 manager
        try {
            Object main = Main.getInstance();
            java.lang.reflect.Field f = Main.class.getDeclaredField("manager");
            f.setAccessible(true);
            Manager ref = (Manager) f.get(main);
            sb.append(",mainMgr=").append(ref == null ? "null" : String.valueOf(System.identityHashCode(ref)));
            sb.append(",mainMgrMascots=").append(ref == null ? -1 : ref.getMascots().size());
            sb.append(",sameCls=").append(ref != null && ref.getClass() == Manager.class);
        } catch (Throwable t) {
            sb.append(",mainErr=").append(t.getClass().getSimpleName());
        }
        for (Mascot m : liveMascots()) {
            sb.append(",[").append(m.getImageSet()).append(']');
        }
        return sb.toString();
    }
}

/*
 * Decompiled with CFR 0.152.
 */
package com.group_finity.mascot.loader;

import com.group_finity.mascot.Main;
import java.io.BufferedReader;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.io.OutputStreamWriter;
import java.io.PrintWriter;
import java.io.Writer;
import java.lang.reflect.Method;
import java.net.BindException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketException;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.FileAttribute;
import java.util.HashMap;
import java.util.Properties;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.logging.Logger;

public class SocketCommandServer {
    private static final Logger LOG = Logger.getLogger(SocketCommandServer.class.getName());
    private static final int DEFAULT_PORT = 17521;
    private static final int MAX_PORT_TRIES = 20;
    private ServerSocket serverSocket;
    private ExecutorService threadPool = Executors.newCachedThreadPool(runnable -> {
        Thread thread = new Thread(runnable, "SocketCmd-Handler");
        thread.setDaemon(true);
        return thread;
    });
    private volatile boolean running = false;
    private Thread acceptThread;
    private volatile int port = -1;
    private static SocketCommandServer instance;

    public static synchronized SocketCommandServer getInstance() {
        if (instance == null) {
            instance = new SocketCommandServer();
        }
        return instance;
    }

    private SocketCommandServer() {
    }

    public synchronized boolean start() {
        if (this.running) {
            LOG.info("SocketCommandServer \u5df2\u5728\u8fd0\u884c");
            return true;
        }
        try {
            InetAddress inetAddress = InetAddress.getByName("127.0.0.1");
            int n = this.getConfiguredPort();
            for (int i = 0; i < 20; ++i) {
                int n2 = n + i;
                try {
                    ServerSocket serverSocket = new ServerSocket();
                    serverSocket.setReuseAddress(true);
                    serverSocket.bind(new InetSocketAddress(inetAddress, n2));
                    this.serverSocket = serverSocket;
                    this.port = n2;
                    this.running = true;
                    this.acceptThread = new Thread(this::acceptLoop, "SocketCmd-Accept");
                    this.acceptThread.setDaemon(true);
                    this.acceptThread.start();
                    this.persistRuntimePort(n2);
                    LOG.info("\u2705 Socket \u547d\u4ee4\u670d\u52a1\u5df2\u542f\u52a8\uff0c\u76d1\u542c 127.0.0.1:" + n2);
                    try {
                        Class<?> clazz = Class.forName("com.group_finity.mascot.plugin.MultiSelectPlugin");
                        clazz.getMethod("getInstance", new Class[0]).invoke(null, new Object[0]);
                        LOG.info("MultiSelectPlugin \u5df2\u968f\u670d\u52a1\u542f\u52a8\u800c\u521d\u59cb\u5316");
                    }
                    catch (Exception exception) {
                        LOG.warning("\u521d\u59cb\u5316 MultiSelectPlugin \u5931\u8d25: " + exception.getMessage());
                    }
                    return true;
                }
                catch (BindException bindException) {
                    if (i != 19) continue;
                    LOG.severe("\u274c \u7aef\u53e3 " + n2 + " \u5df2\u88ab\u5360\u7528: " + bindException.getMessage());
                    continue;
                }
            }
            return false;
        }
        catch (IOException iOException) {
            LOG.severe("\u274c \u542f\u52a8 Socket \u670d\u52a1\u5931\u8d25: " + iOException.getMessage());
            return false;
        }
    }

    private int getConfiguredPort() {
        String string = System.getProperty("jpetrem.socket.port");
        if (string != null) {
            try {
                int n = Integer.parseInt(string.trim());
                if (n > 0 && n <= 65535) {
                    return n;
                }
            }
            catch (NumberFormatException numberFormatException) {
                // empty catch block
            }
        }
        return 17521;
    }

    private void persistRuntimePort(int n) {
        try {
            String string = System.getProperty("user.dir", ".");
            Path path = Path.of(string, "conf");
            Files.createDirectories(path, new FileAttribute[0]);
            Path path2 = path.resolve("runtime.properties");
            Properties properties = new Properties();
            properties.setProperty("socket.port", String.valueOf(n));
            properties.setProperty("socket.bind", "127.0.0.1");
            try (OutputStreamWriter outputStreamWriter = new OutputStreamWriter((OutputStream)new FileOutputStream(path2.toFile()), StandardCharsets.UTF_8);){
                properties.store(outputStreamWriter, "runtime");
            }
        }
        catch (Exception exception) {
            LOG.warning("\u5199\u5165\u8fd0\u884c\u65f6\u7aef\u53e3\u5931\u8d25: " + exception.getMessage());
        }
    }

    private void acceptLoop() {
        while (this.running && !this.serverSocket.isClosed()) {
            try {
                Socket socket = this.serverSocket.accept();
                socket.setSoTimeout(10000);
                this.threadPool.submit(() -> this.handleClient(socket));
            }
            catch (SocketException socketException) {
                if (!this.running) continue;
                LOG.warning("Accept \u5f02\u5e38: " + socketException.getMessage());
            }
            catch (IOException iOException) {
                if (!this.running) continue;
                LOG.warning("Accept IO \u5f02\u5e38: " + iOException.getMessage());
            }
        }
        LOG.info("Socket \u547d\u4ee4\u670d\u52a1\u505c\u6b62");
    }

    /*
     * WARNING - Removed try catching itself - possible behaviour change.
     */
    private void handleClient(Socket socket) {
        String string = socket.getInetAddress().getHostAddress();
        try (BufferedReader bufferedReader = new BufferedReader(new InputStreamReader(socket.getInputStream(), "UTF-8"));
             PrintWriter printWriter = new PrintWriter((Writer)new OutputStreamWriter(socket.getOutputStream(), "UTF-8"), true);){
            String string2 = bufferedReader.readLine();
            if (string2 != null && !string2.isEmpty()) {
                String string3 = this.dispatchCommand(string2.trim());
                printWriter.println(string3);
                LOG.info("[" + string + "] cmd=" + string2 + " \u2192 " + string3);
            }
        }
        catch (SocketTimeoutException socketTimeoutException) {
            LOG.warning("[" + string + "] \u8bfb\u53d6\u8d85\u65f6");
        }
        catch (IOException iOException) {
            LOG.warning("[" + string + "] \u8fde\u63a5\u5f02\u5e38: " + iOException.getMessage());
        }
        finally {
            try {
                socket.close();
            }
            catch (IOException iOException) {}
        }
    }

    /*
     * Enabled force condition propagation
     * Lifted jumps to return sites
     */
    private String dispatchCommand(String string) {
        if (string.equals("ping")) {
            return "pong";
        }
        if (string.startsWith("summon:")) {
            return this.doSummon(string.substring(7));
        }
        if (string.startsWith("summon_n:")) {
            return this.doSummonN(Integer.parseInt(string.substring(9)));
        }
        if (string.equals("dismissall")) {
            return this.doDismissAll();
        }
        if (string.startsWith("setting:scale:")) {
            try {
                double d = Double.parseDouble(string.substring(14));
                Main main = Main.getInstance();
                Method method = main.getClass().getDeclaredMethod("setScaling", Double.TYPE);
                method.setAccessible(true);
                method.invoke((Object)main, d);
                try {
                    Method method2 = main.getClass().getDeclaredMethod("reloadImageSets", new Class[0]);
                    method2.setAccessible(true);
                    method2.invoke((Object)main, new Object[0]);
                    return "OK:scale_set";
                }
                catch (Exception exception) {
                    // empty catch block
                }
                return "OK:scale_set";
            }
            catch (Exception exception) {
                return "ERROR:scale_failed:" + exception.getMessage();
            }
        }
        if (string.startsWith("setting:")) {
            String string2 = string.substring(8);
            int n = string2.lastIndexOf(58);
            if (n <= 0) return "ERROR:bad_setting_format";
            String string3 = string2.substring(0, n);
            boolean bl = Boolean.parseBoolean(string2.substring(n + 1));
            return this.doSetting(string3, bl);
        }
        if (string.equals("quit")) {
            return this.doQuit();
        }
        if (string.equals("stats") || string.startsWith("stats:")) {
            return this.doPetStats(string);
        }
        if (string.startsWith("feed:") && string.substring(5).matches("[A-Za-z_]+")) {
            String string4 = string.substring(5);
            return this.doPetAction("feed", string4);
        }
        if (string.equals("bath") || string.startsWith("bath:")) {
            String string5 = string.length() > 5 ? string.substring(5) : "Rem";
            return this.doPetAction("bath", string5);
        }
        if (string.equals("play") || string.startsWith("play:")) {
            String string6 = string.length() > 5 ? string.substring(5) : "Rem";
            return this.doPetAction("play", string6);
        }
        if (string.equals("pet") || string.startsWith("pet:")) {
            String string7 = string.length() > 4 ? string.substring(4) : "Rem";
            return this.doPetAction("pet", string7);
        }
        if (string.equals("gift") || string.startsWith("gift:")) {
            String string8 = string.length() > 5 ? string.substring(5) : "Rem";
            return this.doPetAction("gift", string8);
        }
        if (string.equals("rest") || string.startsWith("rest:")) {
            String string9 = string.length() > 5 ? string.substring(5) : "Rem";
            return this.doPetAction("rest", string9);
        }
        if (string.equals("drink") || string.startsWith("drink:")) {
            String string10 = string.length() > 6 ? string.substring(6) : "Rem";
            return this.doPetAction("drink", string10);
        }
        if (string.equals("medicine") || string.startsWith("medicine:")) {
            String string11 = string.length() > 9 ? string.substring(9) : "Rem";
            return this.doPetAction("medicine", string11);
        }
        if (string.equals("sleep") || string.startsWith("sleep:")) {
            String string12 = string.length() > 6 ? string.substring(6) : "Rem";
            return this.doPetAction("sleep", string12);
        }
        if (string.equals("study") || string.startsWith("study:")) {
            String string13 = string.length() > 6 ? string.substring(6) : "Rem";
            return this.doPetAction("study", string13);
        }
        if (string.equals("walk") || string.startsWith("walk:")) {
            String string14 = string.length() > 5 ? string.substring(5) : "Rem";
            return this.doPetAction("walk", string14);
        }
        if (string.equals("restore") || string.startsWith("restore:")) {
            String string15 = string.length() > 8 ? string.substring(8) : "Rem";
            return this.doPetAction("restore", string15);
        }
        if (string.equals("list") || string.equals("status")) {
            return this.doListMascots();
        }
        if (string.startsWith("chat:")) {
            return "ERR:ai_disabled:AI\u529f\u80fd\u5df2\u79fb\u9664";
        }
        if (string.equals("chat_status") || string.equals("ai_status")) {
            return "OK:ai_disabled:AI\u529f\u80fd\u5df2\u79fb\u9664";
        }
        if (string.equals("chat_clear") || string.startsWith("chat_clear:")) {
            return "OK:chat_disabled:AI\u529f\u80fd\u5df2\u79fb\u9664";
        }
        if (string.equals("diag:")) {
            return this.doDiag();
        }
        if (string.equals("pos:") || string.startsWith("pos:")) {
            return this.doPos();
        }
        if (string.startsWith("posof:")) {
            return this.doPosOf(string.substring(6));
        }
        if (string.startsWith("act:")) {
            return this.doAct(string.substring(4));
        }
        if (!string.startsWith("physics:")) return "ERROR:unknown_command:" + string;
        try {
            String string16 = string.substring(8);
            Class<?> clazz = Class.forName("com.group_finity.mascot.plugin.PhysicsEngine");
            Object object = clazz.getMethod("getInstance", new Class[0]).invoke(null, new Object[0]);
            if ("enable".equals(string16)) {
                clazz.getMethod("start", new Class[0]).invoke(object, new Object[0]);
                return "OK:physics_enabled";
            }
            clazz.getMethod("stop", new Class[0]).invoke(object, new Object[0]);
            return "OK:physics_disabled";
        }
        catch (Exception exception) {
            try {
                return "ERROR:physics_plugin_error:" + exception.getMessage();
            }
            catch (Exception exception2) {
                return "ERROR:" + exception2.getClass().getSimpleName() + ":" + exception2.getMessage();
            }
        }
    }

    private String doDiag() {
        try {
            return "OK:diag:" + com.group_finity.mascot.Manager.diagInfo();
        } catch (Throwable e) {
            return "ERROR:diag:" + e;
        }
    }

    /// 宠物坐标(液态玻璃气泡用):OK:pos:x,y;x,y;…
    private String doPos() {
        try {
            StringBuilder sb = new StringBuilder("OK:pos:");
            for (com.group_finity.mascot.Mascot m : com.group_finity.mascot.Manager.liveMascots()) {
                java.awt.Point p = m.getAnchor();
                sb.append(p.x).append(",").append(p.y).append(";");
            }
            return sb.toString();
        } catch (Throwable e) {
            return "ERROR:pos:" + e;
        }
    }

    /** 按角色名(imageSet)查第一只在屏宠物的锚点 —— 胶囊控件跟随指定角色 */
    private String doPosOf(String name) {
        try {
            for (com.group_finity.mascot.Mascot m : com.group_finity.mascot.Manager.liveMascots()) {
                if (m.getImageSet().equalsIgnoreCase(name)) {
                    java.awt.Point p = m.getAnchor();
                    return "OK:pos:" + p.x + "," + p.y + ";";
                }
            }
            return "OK:pos:;";   // 该角色未召唤
        } catch (Throwable e) {
            return "ERROR:posof:" + e;
        }
    }

    private String doAct(String string) {
        if (string == null || string.isEmpty()) {
            return "ERROR:act_missing_name";
        }
        try {
        int done = com.group_finity.mascot.Manager.applyBehaviorAll(string);
            if (done > 0) {
                LOG.info("\u2705 \u884c\u4e3a [" + string + "] \u2192 " + done + " \u53ea");
                return "OK:act:" + string + ":" + done;
            }
            if (done == 0) {
                return "ERROR:act_build_failed:" + string;
            }
            return "ERROR:act_no_mascot";
        } catch (Throwable exception) {
            return "ERROR:act_failed:" + exception.getMessage();
        }
    }

    private String doSummon(String string) {
        try {
            Main main = Main.getInstance();
            Method method = null;
            try {
                method = main.getClass().getMethod("createMascot", String.class);
            }
            catch (NoSuchMethodException noSuchMethodException) {
                // empty catch block
            }
            if (method != null) {
                method.invoke((Object)main, string);
            } else {
                main.createMascot(string);
            }
            LOG.info("\u2705 \u53ec\u5524\u6210\u529f: " + string);
            return "OK:summoned:" + string;
        }
        catch (Exception exception) {
            LOG.severe("\u274c \u53ec\u5524\u5931\u8d25 [" + string + "] " + exception.getMessage());
            return "ERROR:summon_failed:" + exception.getMessage();
        }
    }

    private String doSummonN(int n) {
        try {
            Main main = Main.getInstance();
            StringBuilder stringBuilder = new StringBuilder("OK:summoning_").append(n);
            for (int i = 0; i < n; ++i) {
                try {
                    main.createMascot();
                    stringBuilder.append(":").append(i + 1);
                }
                catch (Exception exception) {
                    stringBuilder.append(":fail_").append(i + 1);
                }
                if (i >= n - 1) continue;
                Thread.sleep(200L);
            }
            return stringBuilder.toString();
        }
        catch (Exception exception) {
            return "ERROR:summon_n_failed:" + exception.getMessage();
        }
    }

    private String doDismissAll() {
        // v6.2.72:原先反射找 remove/clear 方法只清列表不 dispose 窗口,残留角色卡在屏上。
        // 改为遍历实时列表逐个 dispose(先拷贝避免并发修改)。
        try {
            int n = 0;
            java.util.List<com.group_finity.mascot.Mascot> alive =
                new java.util.ArrayList<>(com.group_finity.mascot.Manager.liveMascots());
            for (com.group_finity.mascot.Mascot m : alive) {
                try {
                    m.dispose();
                    n++;
                } catch (Throwable ignored) {
                }
            }
            return "OK:dismissed:" + n;
        } catch (Throwable e) {
            return "ERROR:dismiss_failed:" + e;
        }
    }

    private String doSetting(String string, boolean bl) {
        try {
            Main main = Main.getInstance();
            for (Method method : main.getClass().getMethods()) {
                if (!method.getName().toLowerCase().contains("set") || method.getParameterCount() != 1 || method.getParameterTypes()[0] != Boolean.TYPE) continue;
                String string2 = method.getName().toLowerCase();
                if (!this.matchSettingKey(string.toLowerCase(), string2)) continue;
                method.invoke((Object)main, bl);
                return "OK:setting_" + string + "=" + bl;
            }
            return "ERROR:setting_not_found:" + string;
        }
        catch (Exception exception) {
            return "ERROR:setting_error:" + exception.getMessage();
        }
    }

    private boolean matchSettingKey(String string, String string2) {
        if (string.contains("breeding") && string.contains("clone") && string2.contains("breed") && string2.contains("clon")) {
            return true;
        }
        if (string.contains("breeding") && string.contains("transient") && string2.contains("breed") && string2.contains("trans")) {
            return true;
        }
        if (string.equals("throwing") && string2.contains("throw")) {
            return true;
        }
        return string.equals("sound") && string2.contains("sound");
    }

    private static String cnName(String string) {
        HashMap<String, String> hashMap = new HashMap<String, String>();
        hashMap.put("apple", "\u82f9\u679c");
        hashMap.put("burger", "\u6c49\u5821");
        hashMap.put("cake", "\u86cb\u7cd5");
        hashMap.put("pizza", "\u62ab\u8428");
        hashMap.put("sushi", "\u5bff\u53f8");
        hashMap.put("grape", "\u8461\u8404");
        hashMap.put("strawberry", "\u8349\u8393");
        hashMap.put("donut", "\u751c\u751c\u5708");
        return hashMap.getOrDefault(string, string);
    }

    private String doQuit() {
        new Thread(() -> {
            Object object;
            Class<?> clazz;
            try {
                Thread.sleep(500L);
            }
            catch (InterruptedException interruptedException) {
                return;
            }
            try {
                clazz = Class.forName("com.group_finity.mascot.plugin.MultiSelectPlugin");
                object = clazz.getMethod("getInstance", new Class[0]).invoke(null, new Object[0]);
                clazz.getMethod("saveSettings", new Class[0]).invoke(object, new Object[0]);
                System.out.println("[SocketCommandServer] Settings saved before exit");
            }
            catch (Exception exception) {
                System.out.println("[SocketCommandServer] Failed to save settings: " + exception.getMessage());
            }
            try {
                clazz = Class.forName("com.group_finity.mascot.plugin.LlamaManager");
                object = clazz.getMethod("getInstance", new Class[0]).invoke(null, new Object[0]);
                clazz.getMethod("stopServer", new Class[0]).invoke(object, new Object[0]);
            }
            catch (Exception exception) {
                // empty catch block
            }
            this.stop();
            System.exit(0);
        }, "SocketCmd-Quitter").start();
        return "OK:quitting";
    }

    private String doPetStats(String string) {
        try {
            String string2;
            Class<?> clazz = Class.forName("com.group_finity.mascot.plugin.PetStats");
            Object object = clazz.getMethod("getInstance", new Class[0]).invoke(null, new Object[0]);
            String string3 = string2 = string.length() > 6 ? string.substring(6) : "Rem";
            if (string2.isEmpty()) {
                string2 = "Rem";
            }
            Method method = clazz.getMethod("handleCommand", String.class, String.class);
            return (String)method.invoke(object, string, string2);
        }
        catch (ClassNotFoundException classNotFoundException) {
            return "ERR:PetStats_not_available";
        }
        catch (Exception exception) {
            return "ERR:stats_error:" + exception.getMessage();
        }
    }

    private String doPetAction(String string, String string2) {
        try {
            Class<?> clazz = Class.forName("com.group_finity.mascot.plugin.PetStats");
            Object object = clazz.getMethod("getInstance", new Class[0]).invoke(null, new Object[0]);
            if (string2.isEmpty()) {
                string2 = "Rem";
            }
            switch (string) {
                case "feed": {
                    clazz.getMethod("feed", String.class).invoke(object, string2);
                    break;
                }
                case "drink": {
                    clazz.getMethod("drink", String.class).invoke(object, string2);
                    break;
                }
                case "medicine": {
                    clazz.getMethod("medicine", String.class).invoke(object, string2);
                    break;
                }
                case "sleep": {
                    clazz.getMethod("sleep", String.class).invoke(object, string2);
                    break;
                }
                case "study": {
                    clazz.getMethod("study", String.class).invoke(object, string2);
                    break;
                }
                case "walk": {
                    clazz.getMethod("walk", String.class).invoke(object, string2);
                    break;
                }
                case "bath": {
                    clazz.getMethod("bath", String.class).invoke(object, string2);
                    break;
                }
                case "play": {
                    clazz.getMethod("play", String.class).invoke(object, string2);
                    break;
                }
                case "pet": {
                    clazz.getMethod("pet", String.class).invoke(object, string2);
                    break;
                }
                case "gift": {
                    clazz.getMethod("gift", String.class).invoke(object, string2);
                    break;
                }
                case "rest": {
                    clazz.getMethod("rest", String.class).invoke(object, string2);
                    break;
                }
                case "restore": {
                    clazz.getMethod("restoreAll", String.class).invoke(object, string2);
                    break;
                }
                default: {
                    return "ERR:unknown_action:" + string;
                }
            }
            LOG.info("\u2705 \u517b\u6210\u52a8\u4f5c [" + string + "] \u2192 " + string2);
            return "OK:" + string + ":" + string2;
        }
        catch (ClassNotFoundException classNotFoundException) {
            return "ERR:PetStats_not_available";
        }
        catch (Exception exception) {
            return "ERR:action_error:" + string + ":" + exception.getMessage();
        }
    }

    private String doListMascots() {
        try {
            Object object;
            Main main = Main.getInstance();
            StringBuilder stringBuilder = new StringBuilder("OK:mascots:");
            Method method = null;
            for (Method method2 : main.getClass().getMethods()) {
                String string = method2.getName().toLowerCase();
                if ((!string.contains("get") || !string.contains("count") || string.contains("food")) && !string.equals("getActiveMascotCount") && !string.equals("getMascotCount")) continue;
                method = method2;
                break;
            }
            int n = 0;
            if (method != null && (object = method.invoke((Object)main, new Object[0])) instanceof Number) {
                n = ((Number)object).intValue();
            }
            stringBuilder.append(n);
            return stringBuilder.toString();
        }
        catch (Exception exception) {
            return "OK:mascots:unknown";
        }
    }

    private Method findMethod(Object object, String ... stringArray) {
        for (String string : stringArray) {
            try {
                return object.getClass().getMethod(string, new Class[0]);
            }
            catch (NoSuchMethodException noSuchMethodException) {
            }
        }
        return null;
    }

    private Object getManager(Main main) {
        try {
            Method method = main.getClass().getMethod("getManager", new Class[0]);
            return method.invoke((Object)main, new Object[0]);
        }
        catch (Exception exception) {
            return null;
        }
    }

    public void stop() {
        this.running = false;
        try {
            if (this.serverSocket != null && !this.serverSocket.isClosed()) {
                this.serverSocket.close();
            }
        }
        catch (IOException iOException) {
            // empty catch block
        }
        if (this.threadPool != null) {
            this.threadPool.shutdownNow();
        }
        LOG.info("Socket \u547d\u4ee4\u670d\u52a1\u5df2\u505c\u6b62");
    }

    public boolean isRunning() {
        return this.running;
    }

    public int getPort() {
        return this.port > 0 ? this.port : 17521;
    }
}


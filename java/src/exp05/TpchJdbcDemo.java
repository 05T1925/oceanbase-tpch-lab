package exp05;

import java.lang.management.ManagementFactory;
import java.math.BigDecimal;
import java.nio.charset.Charset;
import java.sql.Connection;
import java.sql.DatabaseMetaData;
import java.sql.Driver;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

import static exp05.Out.p;

/**
 * 第 5 章 JDBC 演示：用 TPC-H 库 tpch_2024212936 演示连接、查询、增删改、事务、批处理、异常处理与 SQL 注入。
 *
 * 用法（由 java/run.sh 调用）：java exp05.TpchJdbcDemo <mysql|oceanbase> [--keep] [--steps=5.1,5.3,...]
 *   --keep   结束时保留 e05_ 表（便于 obclient 侧复核），之后用 scripts/clean_copies.sh 清理
 *   --steps  只跑指定步骤（调试用）
 * 所有写操作只针对 e05_ 副本；金表只读。
 */
public final class TpchJdbcDemo {
    private static Db db;
    private static Connection c;   // 主会话：演示语句都在这里执行
    private static Connection v;   // 独立的第二会话：回查已提交数据、制造并发冲突
    private static long cid;       // 两个会话的 CONNECTION_ID（= 服务端 SQL 审计的 sid）
    private static long vid;
    private static final List<String[]> ERRORS = new ArrayList<>();

    private interface Body {
        void run() throws Exception;
    }

    public static void main(String[] args) throws Exception {
        String kind = args.length > 0 ? args[0] : "mysql";
        boolean keep = Arrays.asList(args).contains("--keep");
        Set<String> steps = new HashSet<>();
        for (String a : args) {
            if (a.startsWith("--steps=")) {
                steps.addAll(Arrays.asList(a.substring(8).split(",")));
            }
        }
        long t0 = System.nanoTime();
        db = Db.load(kind);
        step50(kind, keep);

        Out.section("5.1", "连接与元数据");
        Out.sub("DriverManager.getConnection(url, user, password)，未调用 Class.forName");
        p("URL : %s", Db.mask(db.url("")));
        p("用户: %s；密码: %s", db.user, db.maskedPassword());
        long tc = System.nanoTime();
        try (Connection main = db.open(""); Connection verify = db.open("")) {
            p("建立主会话耗时: %s（另建一个独立会话 v 用于回查和制造并发）", Out.ms(System.nanoTime() - tc));
            c = main;
            v = verify;
            cid = ((Number) scalar(c, "SELECT CONNECTION_ID()")).longValue();
            vid = ((Number) scalar(v, "SELECT CONNECTION_ID()")).longValue();
            p("主会话 CONNECTION_ID = %d；回查会话 CONNECTION_ID = %d", cid, vid);

            step("5.1", steps, TpchJdbcDemo::step51);
            // 默认语句超时只有 10 s（E8）。演示程序的两个会话先调大到 60 s（会话级，不改 GLOBAL）；
            // 5.6 的 4012 演示另开一个保持默认值的新连接。
            exec(c, "SET ob_query_timeout = 60000000");
            exec(v, "SET ob_query_timeout = 60000000");
            step("5.2", steps, TpchJdbcDemo::step52);
            boolean needCustomer = steps.isEmpty() || steps.contains("5.3") || steps.contains("5.4")
                    || steps.contains("5.6") || steps.contains("5.8");
            if (needCustomer && !steps.isEmpty() && !steps.contains("5.3")) {
                prepareCustomer();
            }
            step("5.3", steps, TpchJdbcDemo::step53);
            step("5.4", steps, TpchJdbcDemo::step54);
            step("5.5", steps, TpchJdbcDemo::step55);
            step("5.6", steps, TpchJdbcDemo::step56);
            step("5.7", steps, TpchJdbcDemo::step57);
            step("5.8", steps, TpchJdbcDemo::step58);
            printErrorTable();
        } finally {
            cleanup(keep);
        }
        Out.dumpSummary();
        p("%n全部结束，总耗时 %.1f s", (System.nanoTime() - t0) / 1e9);
    }

    private static void step(String id, Set<String> only, Body b) {
        if (!only.isEmpty() && !only.contains(id)) {
            return;
        }
        try {
            b.run();
        } catch (SQLException e) {
            p("!! 步骤 %s 意外失败：%s", id, SqlErrors.describe(e));
            restoreSessions();
        } catch (Exception e) {
            p("!! 步骤 %s 意外失败：%s", id, e);
            restoreSessions();
        }
    }

    // ------------------------------------------------------------------ 5.0 运行环境
    private static void step50(String kind, boolean keep) {
        Out.section("5.0", "运行环境");
        p("时间        : %s", ZonedDateTime.now());
        p("Java        : %s（%s，%s）", System.getProperty("java.version"), System.getProperty("java.vm.name"),
                System.getProperty("java.vendor"));
        p("操作系统    : %s %s", System.getProperty("os.name"), System.getProperty("os.version"));
        p("编码        : file.encoding=%s stdout.encoding=%s native.encoding=%s defaultCharset=%s",
                System.getProperty("file.encoding"), System.getProperty("stdout.encoding"),
                System.getProperty("native.encoding"), Charset.defaultCharset());
        p("JVM 时区    : %s", ZoneId.systemDefault());
        p("最大堆      : %d MiB（run.sh 固定 -Xmx256m）", Runtime.getRuntime().maxMemory() / 1024 / 1024);
        p("宿主空闲内存: %s", freeMemory());
        p("驱动参数    : %s；--keep=%s", kind, keep);
        p("DriverManager 已自动注册的驱动（ServiceLoader 读取 META-INF/services/java.sql.Driver）：");
        DriverManager.drivers().forEach(d -> p("  %s %d.%d  jar=%s", d.getClass().getName(), d.getMajorVersion(),
                d.getMinorVersion(), d.getClass().getProtectionDomain().getCodeSource().getLocation()));
        Out.summary("env.java", System.getProperty("java.version"));
        Out.summary("env.drivers", DriverManager.drivers().map(Driver::getClass).map(Class::getName).toList());
    }

    private static String freeMemory() {
        try {
            var os = (com.sun.management.OperatingSystemMXBean) ManagementFactory.getOperatingSystemMXBean();
            return String.format("%.2f GiB / 共 %.2f GiB", os.getFreeMemorySize() / 1073741824.0,
                    os.getTotalMemorySize() / 1073741824.0);
        } catch (Exception e) {
            return "未知（" + e + "）";
        }
    }

    // ------------------------------------------------------------------ 5.1 连接与元数据
    private static void step51() throws SQLException {
        DatabaseMetaData md = c.getMetaData();
        Out.sub("DatabaseMetaData（驱动视角）");
        p("getDatabaseProductName    = %s", md.getDatabaseProductName());
        p("getDatabaseProductVersion = %s（major.minor = %d.%d）", md.getDatabaseProductVersion(),
                md.getDatabaseMajorVersion(), md.getDatabaseMinorVersion());
        p("getDriverName / Version   = %s / %s", md.getDriverName(), md.getDriverVersion());
        p("JDBC 规范版本             = %d.%d", md.getJDBCMajorVersion(), md.getJDBCMinorVersion());
        p("getURL                    = %s", Db.mask(String.valueOf(md.getURL())));
        p("getUserName               = %s", md.getUserName());
        p("supportsBatchUpdates      = %s；supportsTransactions = %s", md.supportsBatchUpdates(), md.supportsTransactions());
        p("getDefaultTransactionIsolation = %s", iso(md.getDefaultTransactionIsolation()));
        p("supportsTransactionIsolationLevel：RU=%s RC=%s RR=%s SER=%s",
                md.supportsTransactionIsolationLevel(Connection.TRANSACTION_READ_UNCOMMITTED),
                md.supportsTransactionIsolationLevel(Connection.TRANSACTION_READ_COMMITTED),
                md.supportsTransactionIsolationLevel(Connection.TRANSACTION_REPEATABLE_READ),
                md.supportsTransactionIsolationLevel(Connection.TRANSACTION_SERIALIZABLE));
        Out.summary("meta.product", md.getDatabaseProductName() + " " + md.getDatabaseProductVersion());
        Out.summary("meta.driver", md.getDriverName() + " " + md.getDriverVersion());
        Out.summary("meta.user", md.getUserName());
        Out.summary("meta.supportsRU", md.supportsTransactionIsolationLevel(Connection.TRANSACTION_READ_UNCOMMITTED));
        Out.summary("meta.defaultIsolation", iso(md.getDefaultTransactionIsolation()));

        Out.sub("服务端视角");
        query(c, 5, false, "SELECT VERSION() AS version, CURRENT_USER() AS cur_user, USER() AS login_user, "
                + "DATABASE() AS db, CONNECTION_ID() AS conn_id");
        query(c, 5, false, "SHOW TENANT");
        query(c, 5, false, "SELECT @@autocommit AS ac, @@transaction_isolation AS iso, @@ob_query_timeout AS qt, "
                + "@@character_set_client AS cs_client, @@character_set_results AS cs_results, "
                + "@@collation_connection AS coll, @@time_zone AS tz, @@system_time_zone AS sys_tz");
        Out.summary("server.version", scalar(c, "SELECT VERSION()"));
        Out.summary("server.user", scalar(c, "SELECT USER()"));

        Out.sub("默认事务设置");
        p("getAutoCommit() = %s；@@autocommit = %s", c.getAutoCommit(), scalar(c, "SELECT @@autocommit"));
        p("getTransactionIsolation() = %s；@@transaction_isolation = %s", iso(c.getTransactionIsolation()),
                scalar(c, "SELECT @@transaction_isolation"));
        Out.summary("default.autocommit", c.getAutoCommit());
        Out.summary("default.isolation", iso(c.getTransactionIsolation()));

        Out.sub("对照：用户名只写 root（不带 @租户），即指导书示例的写法——直连 OBServer 时进入 sys 租户（只读查询）");
        try (Connection s = db.openAs("oceanbase", "root", "")) {
            p("root / 空密码 / 库 oceanbase → 连接成功（sys 租户 root 为空密码，见 ENV.md §3）");
            query(s, 1, false, "SHOW TENANT");
            query(s, 1, false, "SELECT CURRENT_USER() AS cur_user, USER() AS login_user, DATABASE() AS db");
            Out.summary("user_without_tenant", "tenant=" + scalar(s, "SHOW TENANT"));
        } catch (SQLException e) {
            p("root / 空密码 → %s", SqlErrors.describe(e));
        }
        try (Connection s = db.openAs(db.database, "root", db.password())) {
            p("root / test 租户的密码 → 意外成功");
        } catch (SQLException e) {
            p("root / test 租户的密码 / 库 %s → %s", db.database, SqlErrors.describe(e));
            Out.summary("user_without_tenant.test_pwd", e.getSQLState() + "/" + e.getErrorCode());
        }

        Out.sub("setTransactionIsolation 逐级尝试（先设 SERIALIZABLE 再设 READ_UNCOMMITTED，区分\"拒绝\"与\"映射为 RC\"）");
        int[] seq = {Connection.TRANSACTION_SERIALIZABLE, Connection.TRANSACTION_READ_UNCOMMITTED,
            Connection.TRANSACTION_REPEATABLE_READ, Connection.TRANSACTION_READ_COMMITTED};
        for (int lv : seq) {
            String res = "成功";
            try {
                c.setTransactionIsolation(lv);
            } catch (SQLException e) {
                res = "失败：" + SqlErrors.describe(e);
                if (lv == Connection.TRANSACTION_READ_UNCOMMITTED) {
                    Out.summary("iso.ru", e.getClass().getSimpleName() + " " + e.getSQLState() + "/" + e.getErrorCode());
                }
            }
            p("set %-16s → %s", iso(lv), res);
            p("      之后 getTransactionIsolation() = %s，@@transaction_isolation = %s", iso(c.getTransactionIsolation()),
                    scalar(c, "SELECT @@transaction_isolation"));
            if (lv == Connection.TRANSACTION_READ_UNCOMMITTED) {
                Out.summary("iso.after_ru", scalar(c, "SELECT @@transaction_isolation"));
            }
        }
    }

    // ------------------------------------------------------------------ 5.2 参数化查询
    private static void step52() throws SQLException {
        Out.section("5.2", "参数化查询（PreparedStatement）与 ResultSetMetaData");
        Out.sub("Q1 某国家、余额高于给定值的供应商（同一个 PreparedStatement 换参数执行两次）");
        String q1 = "SELECT s.s_suppkey, s.s_name, n.n_name, s.s_acctbal FROM supplier s "
                + "JOIN nation n ON s.s_nationkey = n.n_nationkey WHERE n.n_name = ? AND s.s_acctbal > ? "
                + "ORDER BY s.s_acctbal DESC, s.s_suppkey";
        try (PreparedStatement ps = c.prepareStatement(q1)) {
            boolean first = true;
            for (String nation : new String[] {"JAPAN", "GERMANY"}) {
                BigDecimal min = new BigDecimal("5000.00");
                Out.sql(q1, nation, min);
                ps.setString(1, nation);
                ps.setBigDecimal(2, min);
                long[] sumKey = {0};
                BigDecimal[] sumBal = {BigDecimal.ZERO};
                long t = System.nanoTime();
                int n;
                try (ResultSet rs = ps.executeQuery()) {
                    n = Out.table(rs, 5, first, r -> {
                        sumKey[0] += r.getLong(1);
                        sumBal[0] = sumBal[0].add(r.getBigDecimal(4));
                    });
                }
                p("耗时 %s；Java 端校验：行数=%d，Σs_suppkey=%d，Σs_acctbal=%s（obclient 复核见 verify_queries.sql）",
                        Out.ms(System.nanoTime() - t), n, sumKey[0], sumBal[0]);
                Out.summary("q1." + nation, n + " rows, sumkey=" + sumKey[0] + ", sumbal=" + sumBal[0]);
                first = false;
            }
        }

        Out.sub("Q2 某客户的订单总数，以及最近 N 笔订单各有几条明细");
        int cust = 10;
        int topN = 5;
        Object total = scalar(c, "SELECT COUNT(*) FROM orders WHERE o_custkey = ?", cust);
        p("客户 %d 的订单数 = %s（基线 07-2.3.4：22 单）", cust, total);
        Out.summary("q2.orders_of_10", total);
        String q2 = "SELECT o.o_orderkey, o.o_orderdate, o.o_orderstatus, o.o_totalprice, COUNT(*) AS line_cnt, "
                + "SUM(l.l_quantity) AS qty FROM orders o JOIN lineitem l ON l.l_orderkey = o.o_orderkey "
                + "WHERE o.o_custkey = ? GROUP BY o.o_orderkey, o.o_orderdate, o.o_orderstatus, o.o_totalprice "
                + "ORDER BY o.o_orderdate DESC, o.o_orderkey DESC LIMIT ?";
        query(c, 10, true, q2, cust, topN);

        Out.sub("Q3 某零件的全部供应商与供应成本");
        query(c, 10, false, "SELECT ps.ps_partkey, ps.ps_suppkey, s.s_name, ps.ps_supplycost, ps.ps_availqty "
                + "FROM partsupp ps JOIN supplier s ON s.s_suppkey = ps.ps_suppkey WHERE ps.ps_partkey = ? "
                + "ORDER BY ps.ps_supplycost", 32);

        Out.sub("DATE 列：订单 1 的 o_orderdate 用多种 getter 读取，检查有无时区偏移");
        String q4 = "SELECT o_orderdate, CAST(o_orderdate AS CHAR) AS as_text FROM orders WHERE o_orderkey = ?";
        Out.sql(q4, 1);
        try (PreparedStatement ps = c.prepareStatement(q4)) {
            ps.setInt(1, 1);
            try (ResultSet rs = ps.executeQuery()) {
                rs.next();
                java.sql.Date d = rs.getDate(1);
                Object o = rs.getObject(1);
                String ld;
                try {
                    ld = String.valueOf(rs.getObject(1, LocalDate.class));
                } catch (SQLException e) {
                    ld = "不支持：" + e.getMessage();
                }
                p("getString        = %s", rs.getString(1));
                p("getDate          = %s（epoch ms = %d，即 JVM 时区 %s 的当天零点）", d, d.getTime(), ZoneId.systemDefault());
                p("getObject        = %s（%s）", o, o.getClass().getName());
                p("getObject(LocalDate) = %s", ld);
                p("getTimestamp     = %s", rs.getTimestamp(1));
                p("服务端 CAST AS CHAR = %s；服务端 @@time_zone = %s", rs.getString(2), scalar(v, "SELECT @@time_zone"));
                Out.summary("date.order1", rs.getString(1) + " / getDate=" + d + " / LocalDate=" + ld);
            }
        }
    }

    // ------------------------------------------------------------------ 5.3 增删改
    private static void prepareCustomer() throws SQLException {
        Out.sub("幂等准备副本：DROP IF EXISTS → CREATE … LIKE → INSERT … SELECT → 加 CHECK");
        exec(c, "DROP TABLE IF EXISTS e05_customer");
        exec(c, "CREATE TABLE e05_customer LIKE customer");
        update(c, "INSERT INTO e05_customer SELECT * FROM customer");
        exec(c, "ALTER TABLE e05_customer ADD CONSTRAINT ck_e05_customer_acctbal CHECK (c_acctbal BETWEEN -1000 AND 10000)");
        p("副本上的约束（E14：LIKE 复制主键、不复制外键；CHECK 为本步新加，业务含义\"余额在 [-1000, 10000] 内\"）：");
        query(v, 10, false, "SELECT constraint_name, constraint_type FROM information_schema.TABLE_CONSTRAINTS "
                + "WHERE table_schema = DATABASE() AND table_name = 'e05_customer' ORDER BY constraint_type");
        query(v, 1, false, "SELECT COUNT(*) AS cnt, SUM(c_acctbal) AS sum_bal FROM e05_customer");
        p("（金表 customer 基线：30000 行，Σc_acctbal = 133753560.27）");
    }

    private static final String INS_CUST = "INSERT INTO e05_customer (c_custkey, c_name, c_address, c_nationkey, c_phone, "
            + "c_acctbal, c_mktsegment, c_comment) VALUES (?, ?, ?, ?, ?, ?, ?, ?)";

    private static Object[] newCustomer(int key) {
        return new Object[] {key, String.format("Customer#%09d", key), "JDBC 测试地址 " + key, 0,
            String.format("10-555-000-%04d", key % 10000), new BigDecimal("100.00"), "BUILDING",
            "JDBC 插入的中文备注：客户" + key};
    }

    private static void step53() throws SQLException {
        Out.section("5.3", "增删改（只在副本 e05_customer 上）");
        prepareCustomer();
        BigDecimal sum0 = (BigDecimal) scalar(v, "SELECT SUM(c_acctbal) FROM e05_customer");

        Out.sub("INSERT：同一个 PreparedStatement 插入 3 个新客户（含中文）");
        int ins = 0;
        for (int k = 30001; k <= 30003; k++) {
            ins += update(c, INS_CUST, newCustomer(k));
        }
        p("回查（独立会话 v）：");
        query(v, 5, false, "SELECT c_custkey, c_name, c_phone, c_acctbal, c_comment, CHAR_LENGTH(c_comment) AS chars, "
                + "LENGTH(c_comment) AS bytes FROM e05_customer WHERE c_custkey > 30000 ORDER BY c_custkey");
        Out.summary("crud.insert", ins);

        Out.sub("UPDATE ①：单行（改余额与备注）");
        update(c, "UPDATE e05_customer SET c_acctbal = c_acctbal + ?, c_comment = ? WHERE c_custkey = ?",
                new BigDecimal("250.50"), "已更新：JDBC 单行 UPDATE", 30001);
        query(v, 1, false, "SELECT c_custkey, c_acctbal, c_comment FROM e05_customer WHERE c_custkey = ?", 30001);

        Out.sub("UPDATE ②：多行——BUILDING 细分市场中余额为负的客户每人补贴 50.00");
        List<Object> pre = row(v, "SELECT COUNT(*), SUM(c_acctbal) FROM e05_customer WHERE c_mktsegment = ? AND c_acctbal < 0",
                "BUILDING");
        p("执行前：符合条件 %s 行，余额合计 %s（金表同条件：617 行，-297248.65）", pre.get(0), pre.get(1));
        BigDecimal sumA = (BigDecimal) scalar(v, "SELECT SUM(c_acctbal) FROM e05_customer");
        int n2 = update(c, "UPDATE e05_customer SET c_acctbal = c_acctbal + ? WHERE c_mktsegment = ? AND c_acctbal < 0",
                new BigDecimal("50.00"), "BUILDING");
        BigDecimal sumB = (BigDecimal) scalar(v, "SELECT SUM(c_acctbal) FROM e05_customer");
        p("全表余额合计 %s → %s，增量 %s（应为 50.00 × %d = %s）", sumA, sumB, sumB.subtract(sumA), n2,
                new BigDecimal("50.00").multiply(BigDecimal.valueOf(n2)));
        Out.summary("crud.update_multi", n2 + " rows, delta=" + sumB.subtract(sumA));

        Out.sub("UPDATE ③：值不变的更新——JDBC 返回的是\"匹配行数\"还是\"实际改变行数\"");
        int n3 = update(c, "UPDATE e05_customer SET c_mktsegment = c_mktsegment WHERE c_custkey BETWEEN ? AND ?", 1, 10);
        p("executeUpdate 返回 %d（10 行匹配、0 行实际改变；obclient 对同一语句显示 Rows matched: 10  Changed: 0）", n3);
        Out.summary("crud.update_noop_returns", n3);

        Out.sub("DELETE ①：删除刚插入的 30002、30003");
        int d1 = update(c, "DELETE FROM e05_customer WHERE c_custkey BETWEEN ? AND ?", 30002, 30003);

        Out.sub("DELETE ②：删除从未下过单、且余额低于 -900 的客户（子查询读金表 orders，只读）");
        String cond = "c_acctbal < ? AND NOT EXISTS (SELECT 1 FROM orders o WHERE o.o_custkey = e05_customer.c_custkey)";
        Object expect = scalar(v, "SELECT COUNT(*) FROM e05_customer WHERE " + cond, new BigDecimal("-900"));
        p("执行前用同一条件计数：%s 行", expect);
        int d2 = update(c, "DELETE FROM e05_customer WHERE " + cond, new BigDecimal("-900"));
        p("回查：");
        query(v, 1, false, "SELECT COUNT(*) AS cnt, SUM(c_acctbal) AS sum_bal, "
                + "SUM(c_custkey > 30000) AS new_rows FROM e05_customer");
        p("预期行数 = 30000 + %d - %d - %d = %d", ins, d1, d2, 30000 + ins - d1 - d2);
        Out.summary("crud.delete", d1 + " + " + d2 + " (expect " + expect + ")");
        Out.summary("crud.final_rows", scalar(v, "SELECT COUNT(*) FROM e05_customer"));
        p("（副本初始合计 %s）", sum0);
    }

    // ------------------------------------------------------------------ 5.4 事务：转账三版本
    private enum Handling { ROLLBACK, SWALLOW_THEN_COMMIT }

    private static void step54() throws SQLException {
        Out.section("5.4", "事务：两个客户之间转账（同一事务内一扣一加）");
        p("副本上的 CHECK：c_acctbal BETWEEN -1000 AND 10000。客户 45 的余额 9983.38，再转入 500 会越过上限。");
        BigDecimal amt = new BigDecimal("500.00");
        transfer("(a) 正常：3 → 2 转 500.00，commit", 3, 2, amt, Handling.ROLLBACK, true);
        transfer("(b) 出错：3 → 45 转 500.00，第二条 UPDATE 违反 CHECK（3819）→ catch 中 rollback()", 3, 45, amt,
                Handling.ROLLBACK, false);
        transfer("(b') 出错：3 → 99999（不存在）转 500.00，影响行数 0 → 应用主动抛错 → rollback()", 3, 99999, amt,
                Handling.ROLLBACK, false);
        transfer("(c) 反例：同 (b)，但 catch 里吞掉异常后直接 commit()", 3, 45, amt, Handling.SWALLOW_THEN_COMMIT, false);
        Out.sub("三个账户的最终余额（独立会话 v）");
        query(v, 5, false, "SELECT c_custkey, c_acctbal FROM e05_customer WHERE c_custkey IN (2, 3, 45) ORDER BY c_custkey");
        p("初值（金表）：2 = 121.65，3 = 7498.12，45 = 9983.38。预期：2 = 621.65（a）；3 = 6498.12（a 与 c 各扣 500）；45 不变。");
    }

    private static BigDecimal balance(int key) throws SQLException {
        Object o = scalar(v, "SELECT c_acctbal FROM e05_customer WHERE c_custkey = ?", key);
        return o == null ? null : (BigDecimal) o;
    }

    private static BigDecimal nz(BigDecimal b) {
        return b == null ? BigDecimal.ZERO : b;
    }

    private static void transfer(String label, int from, int to, BigDecimal amt, Handling h, boolean showIsolation)
            throws SQLException {
        Out.sub(label);
        BigDecimal f0 = balance(from);
        BigDecimal t0 = balance(to);
        BigDecimal s0 = nz(f0).add(nz(t0));
        p("转账前（v 回查）：%d = %s，%d = %s，合计 = %s", from, f0, to, t0, s0);
        c.setAutoCommit(false);
        try {
            int n1 = update(c, "UPDATE e05_customer SET c_acctbal = c_acctbal - ? WHERE c_custkey = ?", amt, from);
            if (n1 != 1) {
                throw new SQLException("转出账户 " + from + " 不存在（影响行数 " + n1 + "）", "02000", 0);
            }
            p("扣款后服务端事务状态：%s", txState(cid));
            if (showIsolation) {
                p("此刻独立会话 v 读到 %d 的余额 = %s（未提交的扣款对其他会话不可见）", from, balance(from));
            }
            int n2 = update(c, "UPDATE e05_customer SET c_acctbal = c_acctbal + ? WHERE c_custkey = ?", amt, to);
            if (n2 != 1) {
                throw new SQLException("转入账户 " + to + " 不存在（影响行数 " + n2 + "）", "02000", 0);
            }
            c.commit();
            p("commit() 成功");
        } catch (SQLException e) {
            p("捕获异常：%s", SqlErrors.describe(e));
            p("出错后、处理前的服务端事务状态：%s（扣款那条语句的修改仍在这个事务里）", txState(cid));
            if (h == Handling.ROLLBACK) {
                c.rollback();
                p("→ catch 中 rollback()");
            } else {
                p("→ 反例：吞掉异常，继续 commit()");
                c.commit();
                p("commit() 成功，没有任何报错");
            }
        } finally {
            c.setAutoCommit(true);
        }
        BigDecimal f1 = balance(from);
        BigDecimal t1 = balance(to);
        BigDecimal s1 = nz(f1).add(nz(t1));
        p("转账后（v 回查）：%d = %s，%d = %s，合计 = %s；合计变化 %s", from, f1, to, t1, s1, s1.subtract(s0));
        Out.summary("txn." + label.substring(0, label.indexOf(')') + 1),
                from + ":" + f0 + "->" + f1 + ", " + to + ":" + t0 + "->" + t1 + ", sumDelta=" + s1.subtract(s0));
    }

    private static String txState(long sid) throws SQLException {
        List<Object> r = row(v, "SELECT tx_id, state, isolation_level FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS "
                + "WHERE session_id = ?", sid);
        return r == null ? "无活动事务" : "tx_id=" + r.get(0) + " state=" + r.get(1) + " isolation=" + r.get(2);
    }

    // ------------------------------------------------------------------ 5.5 批处理 4 档
    private static final String BATCH_INS = "INSERT INTO e05_batch (id, k, v, amt, d) VALUES (?, ?, ?, ?, ?)";
    private static final String[] MODE_NAME = {"",
        "① autocommit=true，逐条 executeUpdate",
        "② autocommit=false，逐条 executeUpdate，最后 1 次 commit",
        "③ addBatch/executeBatch（不加 rewriteBatchedStatements），autocommit=false + commit",
        "④ 同 ③ + rewriteBatchedStatements=true",
        "④' 同 ④ 但 autocommit=true（补充）"};

    private static void step55() throws Exception {
        Out.section("5.5", "批处理：同一张空表 e05_batch，每档 1000 行，各 3 次取中位数");
        p("宿主空闲内存: %s", freeMemory());
        exec(c, "DROP TABLE IF EXISTS e05_batch");
        exec(c, "CREATE TABLE e05_batch (id INT PRIMARY KEY, k INT NOT NULL, v VARCHAR(64) NOT NULL, "
                + "amt DECIMAL(12,2) NOT NULL, d DATE NOT NULL)");
        p("插入语句：%s", BATCH_INS);
        p("口径：客户端 System.nanoTime() 计时，从第一条语句发出到 commit/executeBatch 返回；每次运行前由会话 v 清空表；"
                + "5 档轮流执行（第 1 轮 ①②③④④'，第 2 轮 …），减少时间漂移的影响；正式运行前每档先预热 100 行（不计时）。");
        try (Connection r = db.open("rewriteBatchedStatements=true")) {
            exec(r, "SET ob_query_timeout = 60000000");
            long rid = ((Number) scalar(r, "SELECT CONNECTION_ID()")).longValue();
            p("rewrite 连接 URL：%s，CONNECTION_ID = %d", Db.mask(db.url("rewriteBatchedStatements=true")), rid);
            for (int m = 1; m <= 5; m++) {
                runBatch(m, m <= 3 ? c : r, 100, false);
            }
            Map<Integer, List<Long>> times = new TreeMap<>();
            Map<Integer, List<Object>> audits = new TreeMap<>();
            for (int round = 1; round <= 3; round++) {
                Out.sub("第 " + round + " 轮");
                for (int m = 1; m <= 5; m++) {
                    Connection cn = m <= 3 ? c : r;
                    long sid = m <= 3 ? cid : rid;
                    long srv0 = ((Number) scalar(v, "SELECT TIME_TO_USEC(NOW(6))")).longValue();
                    long[] tt = runBatch(m, cn, 1000, round == 1);
                    long ns = tt[0];
                    long srv1 = ((Number) scalar(v, "SELECT TIME_TO_USEC(NOW(6))")).longValue();
                    Object cnt = scalar(v, "SELECT COUNT(*) FROM e05_batch");
                    Thread.sleep(300);
                    List<Object> a = row(v, "SELECT COUNT(*), COUNT(DISTINCT tx_id), SUM(affected_rows), "
                            + "ROUND(AVG(elapsed_time)), SUM(elapsed_time) FROM oceanbase.GV$OB_SQL_AUDIT "
                            + "WHERE sid = ? AND request_time BETWEEN ? AND ? AND query_sql LIKE 'INSERT INTO e05_batch%'",
                            sid, srv0, srv1);
                    List<Object> cm = row(v, "SELECT COUNT(*), SUM(elapsed_time) FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = ? "
                            + "AND request_time BETWEEN ? AND ? AND UPPER(query_sql) LIKE 'COMMIT%'", sid, srv0, srv1);
                    Object commits = cm.get(0);
                    p("%s：%s（其中 commit() %s）  表内行数=%s", MODE_NAME[m], Out.ms(ns), Out.ms(tt[1]), cnt);
                    p("    服务端审计：INSERT 语句 %s 条，事务 %s 个，affected %s，单条平均 %s µs，合计 %s µs；COMMIT 语句 %s 条，耗时 %s µs",
                            a.get(0), a.get(1), a.get(2), a.get(3), a.get(4), commits, cm.get(1));
                    times.computeIfAbsent(m, k -> new ArrayList<>()).add(ns);
                    List<Object> keepA = new ArrayList<>(a);
                    keepA.add(commits);
                    audits.put(m, keepA);
                }
            }
            Out.sub("汇总（耗时取 3 次中位数；服务端列取第 3 轮的审计）");
            p("| 档 | 3 次耗时 (ms) | 中位数 (ms) | 每行 (ms) | 服务端 INSERT 语句数 | 事务数 | COMMIT 语句数 | 服务端单条平均 (µs) |");
            for (int m = 1; m <= 5; m++) {
                List<Long> ts = new ArrayList<>(times.get(m));
                List<String> each = ts.stream().map(x -> String.format("%.1f", x / 1e6)).toList();
                ts.sort(null);
                double med = ts.get(1) / 1e6;
                List<Object> a = audits.get(m);
                p("| %s | %s | %.1f | %.3f | %s | %s | %s | %s |", MODE_NAME[m], String.join(" / ", each), med,
                        med / 1000, a.get(0), a.get(1), a.get(5), a.get(3));
                Out.summary("batch.m" + m, String.format("median=%.1f ms; runs=%s; stmts=%s; txs=%s; commits=%s; avg_us=%s",
                        med, each, a.get(0), a.get(1), a.get(5), a.get(3)));
            }
        }
    }

    /** 按档位插入 rows 行，返回 {总耗时, 其中 commit() 耗时}（纳秒）。verbose 时打印 executeBatch 的返回数组摘要。 */
    private static long[] runBatch(int mode, Connection cn, int rows, boolean verbose) throws SQLException {
        exec(v, "DELETE FROM e05_batch", false);
        LocalDate day = LocalDate.of(2026, 11, 17);
        long t;
        long tc = 0;
        int[] res = null;
        try (PreparedStatement ps = cn.prepareStatement(BATCH_INS)) {
            boolean ac = mode == 1 || mode == 5;
            cn.setAutoCommit(ac);
            t = System.nanoTime();
            for (int i = 1; i <= rows; i++) {
                ps.setInt(1, i);
                ps.setInt(2, i % 97);
                ps.setString(3, "row-" + i + "-批处理");
                ps.setBigDecimal(4, BigDecimal.valueOf(i, 2));
                ps.setDate(5, java.sql.Date.valueOf(day));
                if (mode <= 2) {
                    ps.executeUpdate();
                } else {
                    ps.addBatch();
                }
            }
            if (mode >= 3) {
                res = ps.executeBatch();
            }
            if (!ac) {
                tc = System.nanoTime();
                cn.commit();
                tc = System.nanoTime() - tc;
            }
            t = System.nanoTime() - t;
        } finally {
            cn.setAutoCommit(true);
        }
        if (verbose && res != null) {
            Map<Integer, Integer> hist = new LinkedHashMap<>();
            for (int x : res) {
                hist.merge(x, 1, Integer::sum);
            }
            p("    [%s] executeBatch 返回数组：长度 %d，取值分布 %s（-2 = Statement.SUCCESS_NO_INFO）",
                    MODE_NAME[mode].substring(0, MODE_NAME[mode].indexOf(' ')), res.length, hist);
            Out.summary("batch.m" + mode + ".returns", "len=" + res.length + " " + hist);
        }
        return new long[] {t, tc};
    }

    // ------------------------------------------------------------------ 5.6 异常处理
    private static void step56() throws Exception {
        Out.section("5.6", "异常处理：按 ErrorCode + SQLState 分类（SqlErrors.classify）");
        p("每个用例：执行 → 打印异常类 / SQLState / ErrorCode / 分类 / 影响范围 / 建议 → 再执行 SELECT 1 检查连接是否仍可用。");
        exec(c, "DROP TABLE IF EXISTS e05_fk_child");
        exec(c, "DROP TABLE IF EXISTS e05_fk_parent");
        exec(c, "CREATE TABLE e05_fk_parent (id INT PRIMARY KEY, name VARCHAR(20) NOT NULL)");
        exec(c, "CREATE TABLE e05_fk_child (id INT PRIMARY KEY, pid INT NOT NULL, "
                + "CONSTRAINT fk_e05_child_parent FOREIGN KEY (pid) REFERENCES e05_fk_parent (id))");
        update(c, "INSERT INTO e05_fk_parent VALUES (?, ?)", 1, "p1");
        update(c, "INSERT INTO e05_fk_child VALUES (?, ?)", 1, 1);

        errCase("E01", "主键重复（插入 c_custkey = 1）", c, () -> update(c, INS_CUST, newCustomer(1)));
        Object[] nullName = newCustomer(30010);
        nullName[1] = null;
        errCase("E02", "NOT NULL 违例（c_name = NULL）", c, () -> update(c, INS_CUST, nullName));
        Object[] longPhone = newCustomer(30011);
        longPhone[4] = "10-555-000-0011-EXTRA";
        errCase("E03", "数据过长（c_phone 21 字符 > CHAR(15)）", c, () -> update(c, INS_CUST, longPhone));
        errCase("E04", "CHECK 违例（余额改为 20000）", c, () -> update(c,
                "UPDATE e05_customer SET c_acctbal = ? WHERE c_custkey = ?", new BigDecimal("20000"), 1));
        errCase("E05", "外键违例：子表引用不存在的父行", c, () -> update(c, "INSERT INTO e05_fk_child VALUES (?, ?)", 2, 99));
        errCase("E06", "外键违例：删除仍被引用的父行", c, () -> update(c, "DELETE FROM e05_fk_parent WHERE id = ?", 1));
        errCase("E07", "服务端语法错误：execute(\"SELEC 1\")", c, () -> {
            try (Statement st = c.createStatement()) {
                Out.sql("SELEC 1（Statement.execute）");
                st.execute("SELEC 1");
            }
        });
        errCase("E08", "同一错句改用 executeQuery(\"SELEC 1\")", c, () -> {
            try (Statement st = c.createStatement()) {
                Out.sql("SELEC 1（Statement.executeQuery）");
                st.executeQuery("SELEC 1").close();
            }
        });
        errCase("E09", "表不存在", c, () -> query(c, 1, false, "SELECT * FROM e05_no_such_table"));
        errCase("E10", "列不存在", c, () -> query(c, 1, false, "SELECT no_such_col FROM e05_customer"));
        errCase("E11", "setTransactionIsolation(READ_UNCOMMITTED)", c,
                () -> c.setTransactionIsolation(Connection.TRANSACTION_READ_UNCOMMITTED));
        errCase("E12", "密码错误", null, () -> db.openAs(db.database, db.user, "wrong-password").close());
        errCase("E13", "库名写成指导书的 tpc", null, () -> db.openAs("tpc", db.user, db.password()).close());
        try (Connection fresh = db.open("")) {
            p("%nE14 另开新连接（保持默认 ob_query_timeout = %s µs）", scalar(fresh, "SELECT @@ob_query_timeout"));
            errCase("E14", "语句超时：SELECT SLEEP(11)，会话默认 10 s", fresh, () -> query(fresh, 1, false, "SELECT SLEEP(11)"));
        }
        errCase("E15", "驱动超时：setQueryTimeout(1) 后 SELECT SLEEP(3)", c, () -> {
            try (PreparedStatement ps = c.prepareStatement("SELECT SLEEP(3)")) {
                ps.setQueryTimeout(1);
                Out.sql("SELECT SLEEP(3)（setQueryTimeout(1)）");
                ps.executeQuery().close();
            }
        });
        lockWaitCase();
        deadlockCase();
        restoreSessions();
    }

    /** E16：锁等待超时。v 持有 5 号客户的行锁，c 在 autocommit=false 下更新同一行。 */
    private static void lockWaitCase() throws SQLException {
        Out.sub("E16 锁等待超时（两个会话）");
        v.setAutoCommit(false);
        c.setAutoCommit(false);
        try {
            update(v, "UPDATE e05_customer SET c_acctbal = c_acctbal + 1 WHERE c_custkey = ?", 5);
            p("会话 v 持有 5 号行锁，未提交。会话 c：ob_trx_lock_timeout = 2 s，ob_query_timeout = 5 s（两者谁先到看哪个生效）");
            exec(c, "SET ob_trx_lock_timeout = 2000000");
            exec(c, "SET ob_query_timeout = 5000000");
            update(c, "UPDATE e05_customer SET c_acctbal = c_acctbal + 2 WHERE c_custkey = ?", 6);
            p("c 先成功更新 6 号（事务里有一条已成功的修改）；c 的事务：%s", txState(cid));
            errCase("E16", "锁等待超时（c 更新被 v 锁住的 5 号）", c,
                    () -> update(c, "UPDATE e05_customer SET c_acctbal = c_acctbal + 2 WHERE c_custkey = ?", 5));
            p("1205 之后 c 的事务：%s；c 读自己的 6 号 = %s（之前的修改仍在）", txState(cid),
                    scalar(c, "SELECT c_acctbal FROM e05_customer WHERE c_custkey = ?", 6));
        } finally {
            c.rollback();
            v.rollback();
            c.setAutoCommit(true);
            v.setAutoCommit(true);
            exec(c, "SET ob_trx_lock_timeout = -1");
            exec(c, "SET ob_query_timeout = 60000000");
        }
    }

    /** E17/E18：死锁。c 先改 6 号、v 后改 7 号，然后交叉请求；预期后开始的 v 被选为牺牲者（第 9 章 E19④）。 */
    private static void deadlockCase() throws Exception {
        Out.sub("E17/E18 死锁（两个会话交叉加锁）");
        ExecutorService pool = Executors.newFixedThreadPool(2, rnb -> {
            Thread t = new Thread(rnb);
            t.setDaemon(true);
            return t;
        });
        c.setAutoCommit(false);
        v.setAutoCommit(false);
        try {
            exec(c, "SET ob_query_timeout = 15000000");
            exec(v, "SET ob_query_timeout = 15000000");
            update(c, "UPDATE e05_customer SET c_acctbal = c_acctbal + 10 WHERE c_custkey = ?", 6);
            Thread.sleep(50);
            update(v, "UPDATE e05_customer SET c_acctbal = c_acctbal + 20 WHERE c_custkey = ?", 7);
            long t0 = System.nanoTime();
            Future<String> fc = pool.submit(() -> crossUpdate(c, "c", 7, 10, t0));
            Thread.sleep(300);
            Future<String> fv = pool.submit(() -> crossUpdate(v, "v", 6, 20, t0));
            String rc = fc.get(20, TimeUnit.SECONDS);
            String rv = fv.get(20, TimeUnit.SECONDS);
            p("会话 c：%s", rc);
            p("会话 v：%s", rv);
            Connection victim = rv.startsWith("ERR") ? v : (rc.startsWith("ERR") ? c : null);
            Connection winner = victim == v ? c : v;
            if (victim != null) {
                String vname = victim == v ? "v" : "c";
                errCase("E18", "牺牲者（会话 " + vname + "）随后 commit()", victim, victim::commit);
            }
            winner.commit();
            p("胜者 commit() 成功");
        } finally {
            safeRollback(c);
            safeRollback(v);
            c.setAutoCommit(true);
            v.setAutoCommit(true);
            exec(c, "SET ob_query_timeout = 60000000");
            exec(v, "SET ob_query_timeout = 60000000");
            pool.shutdownNow();
        }
        query(v, 5, false, "SELECT c_custkey, c_acctbal FROM e05_customer WHERE c_custkey IN (6, 7) ORDER BY c_custkey");
        p("金表初值：6 = 7638.57，7 = 9561.95。胜者的两次修改生效（c 胜：各 +10；v 胜：各 +20），牺牲者的修改全部回滚。");
    }

    private static String crossUpdate(Connection cn, String name, int key, int delta, long t0) {
        String sql = "UPDATE e05_customer SET c_acctbal = c_acctbal + " + delta + " WHERE c_custkey = " + key;
        try (Statement st = cn.createStatement()) {
            int n = st.executeUpdate(sql);
            return String.format("OK  %s → %d 行，%.3f s 时返回", sql, n, (System.nanoTime() - t0) / 1e9);
        } catch (SQLException e) {
            recordError("E17", "死锁：会话 " + name + " 被选为牺牲者", e, (System.nanoTime() - t0) / 1e6, "见下");
            return String.format("ERR %s → %.3f s 时 %s", sql, (System.nanoTime() - t0) / 1e9, SqlErrors.describe(e));
        }
    }

    private static void errCase(String id, String title, Connection cn, Body body) {
        Out.sub(id + " " + title);
        long t = System.nanoTime();
        try {
            body.run();
            p("（没有抛出异常，耗时 %s）", Out.ms(System.nanoTime() - t));
            ERRORS.add(new String[] {id, title, "无异常", "", "", "", "", "", ""});
        } catch (SQLException e) {
            double ms = (System.nanoTime() - t) / 1e6;
            p("耗时 %.1f ms；%s", ms, SqlErrors.describe(e));
            String ok = "—";
            if (cn != null) {
                try {
                    ok = "SELECT 1 → " + scalar(cn, "SELECT 1");
                } catch (SQLException e2) {
                    ok = "不可用：" + e2.getErrorCode();
                }
                p("之后同一连接 %s", ok);
            }
            recordError(id, title, e, ms, ok);
        } catch (Exception e) {
            p("非 SQLException：%s", e);
            ERRORS.add(new String[] {id, title, e.getClass().getName(), "", "", "", "", "", ""});
        }
    }

    private static void recordError(String id, String title, SQLException e, double ms, String connOk) {
        SqlErrors.Info i = SqlErrors.classify(e);
        ERRORS.add(new String[] {id, title, e.getClass().getSimpleName(), e.getSQLState(), String.valueOf(e.getErrorCode()),
            i.category(), i.scope().name(), connOk, String.format("%.0f", ms)});
        Out.summary("err." + id, e.getClass().getName() + " | " + e.getSQLState() + " | " + e.getErrorCode());
    }

    private static void printErrorTable() {
        Out.section("5.6b", "异常分类汇总表（5.6 与 5.8 中捕获的全部异常）");
        p("| 编号 | 场景 | 异常类 | SQLState | ErrorCode | 分类 | 影响范围 | 之后连接 | 耗时 ms |");
        p("|---|---|---|---|---|---|---|---|---|");
        for (String[] r : ERRORS) {
            p("| %s |", String.join(" | ", r));
        }
    }

    // ------------------------------------------------------------------ 5.7 SQL 注入对照
    private static void step57() throws SQLException {
        Out.section("5.7", "SQL 注入对照：按客户名查询（读金表 customer，只读）");
        String base = "SELECT c_custkey, c_name, c_acctbal FROM customer WHERE c_name = ";
        String bad = "' OR '1'='1";
        for (String input : new String[] {"Customer#000000001", bad}) {
            Out.sub("Statement 字符串拼接，输入：" + input);
            String sql = base + "'" + input + "'";
            p("实际发送的 SQL：%s", sql);
            try (Statement st = c.createStatement(); ResultSet rs = st.executeQuery(sql)) {
                int n = Out.table(rs, 3, false);
                Out.summary("inject.statement." + (input.equals(bad) ? "bad" : "normal"), n);
            }
        }
        Out.sub("PreparedStatement 参数绑定，输入：" + bad);
        String psql = base + "?";
        try (PreparedStatement ps = c.prepareStatement(psql)) {
            ps.setString(1, bad);
            Out.sql(psql, bad);
            try (ResultSet rs = ps.executeQuery()) {
                int n = Out.table(rs, 3, false);
                Out.summary("inject.prepared.bad", n);
            }
            p("驱动对该 PreparedStatement 的 toString()：%s", ps);
        }
        Out.sub("服务端 SQL 审计：主会话最近收到的 3 条客户名查询（证明服务端实际收到的文本）");
        sleep(300);
        query(v, 3, false, "SELECT query_sql, return_rows, params_value FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = ? "
                + "AND query_sql LIKE 'SELECT c_custkey, c_name, c_acctbal FROM customer%' ORDER BY request_time DESC LIMIT 3", cid);

        Out.sub("对照：服务端预处理（useServerPrepStmts=true），参数与语句分开传输");
        try (Connection sp = db.open("useServerPrepStmts=true")) {
            long sid = ((Number) scalar(sp, "SELECT CONNECTION_ID()")).longValue();
            try (PreparedStatement ps = sp.prepareStatement(psql)) {
                ps.setString(1, bad);
                try (ResultSet rs = ps.executeQuery()) {
                    int n = Out.table(rs, 3, false);
                    Out.summary("inject.serverps.bad", n);
                }
                p("toString()：%s", ps);
            }
            sleep(300);
            query(v, 3, false, "SELECT query_sql, return_rows, params_value, ps_client_stmt_id FROM oceanbase.GV$OB_SQL_AUDIT "
                    + "WHERE sid = ? AND query_sql LIKE 'SELECT c_custkey, c_name, c_acctbal FROM customer%' "
                    + "ORDER BY request_time DESC LIMIT 3", sid);
        }
    }

    // ------------------------------------------------------------------ 5.8 RR 下并发更新：6235 与重试整个事务
    private interface TxBody {
        void run(int attempt) throws SQLException;
    }

    private static void step58() throws SQLException {
        Out.section("5.8", "（选做）并发\"读-改-写\"：RC 下丢失修改 vs RR 下 6235 + 重试整个事务");
        p("业务：读出余额，在 Java 里算出新余额（-30），再写回。读与写之间，会话 v 给同一客户 +100 并提交。");
        Out.sub("RC，不重试（9 号客户，金表 8324.07）");
        int a1 = inTransaction(Connection.TRANSACTION_READ_COMMITTED, 1, attempt -> readModifyWrite(9, attempt));
        BigDecimal r9 = balance(9);
        p("RC：尝试 %d 次后提交，最终 9 号 = %s（正确应为 8324.07 + 100 - 30 = 8394.07；v 的 +100 被覆盖 = 丢失修改）", a1, r9);
        Out.summary("rmw.rc", "attempts=" + a1 + ", final=" + r9);

        Out.sub("RR + 遇 6235 回滚并重试整个事务（8 号客户，金表 6819.74）");
        int a2 = inTransaction(Connection.TRANSACTION_REPEATABLE_READ, 3, attempt -> readModifyWrite(8, attempt));
        BigDecimal r8 = balance(8);
        p("RR：尝试 %d 次后提交，最终 8 号 = %s（应为 6819.74 + 100 - 30 = 6889.74）", a2, r8);
        Out.summary("rmw.rr", "attempts=" + a2 + ", final=" + r8);
        p("说明：6235 本身只撤销这一条 UPDATE（第 9 章），但事务的快照已经过时，只重试这条语句会一直冲突，"
                + "所以重试的单位是整个事务：rollback → 重新开始（新快照）→ 重新读 → 重新计算 → 写回 → commit。");
    }

    private static void readModifyWrite(int key, int attempt) throws SQLException {
        BigDecimal bal = (BigDecimal) scalar(c, "SELECT c_acctbal FROM e05_customer WHERE c_custkey = ?", key);
        p("  第 %d 次尝试：c 读到 %d 号余额 %s（%s）", attempt, key, bal, txState(cid));
        if (attempt == 1) {
            update(v, "UPDATE e05_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey = ?", key);
            p("  会话 v（自动提交）已给 %d 号 +100 并提交", key);
        }
        BigDecimal nb = bal.subtract(new BigDecimal("30.00"));
        update(c, "UPDATE e05_customer SET c_acctbal = ? WHERE c_custkey = ?", nb, key);
    }

    private static int inTransaction(int isolation, int maxAttempts, TxBody body) throws SQLException {
        int old = c.getTransactionIsolation();
        c.setTransactionIsolation(isolation);
        p("setTransactionIsolation(%s) 后 @@transaction_isolation = %s；setAutoCommit(false)", iso(isolation), sessionIso());
        c.setAutoCommit(false);
        try {
            for (int attempt = 1; ; attempt++) {
                try {
                    body.run(attempt);
                    c.commit();
                    p("  commit() 成功");
                    return attempt;
                } catch (SQLException e) {
                    SqlErrors.Info info = SqlErrors.classify(e);
                    p("  第 %d 次尝试失败：%s", attempt, SqlErrors.describe(e));
                    if (e.getErrorCode() == 6235) {
                        recordError("E19", "RR 下更新快照后已被他人修改的行", e, 0, "rollback 后重试");
                    }
                    safeRollback(c);
                    if (!info.retryWholeTransaction() || attempt >= maxAttempts) {
                        throw e;
                    }
                    p("  → rollback()，重试整个事务");
                }
            }
        } finally {
            c.setAutoCommit(true);
            c.setTransactionIsolation(old);
        }
    }

    private static String sessionIso() throws SQLException {
        return String.valueOf(scalar(c, "SELECT @@transaction_isolation"));
    }

    // ------------------------------------------------------------------ 收尾与工具方法
    private static void cleanup(boolean keep) {
        Out.section("5.10", "收尾：删除 e05_ 表");
        try (Connection x = db.open("")) {
            if (keep) {
                p("--keep：保留 e05_ 表，供 obclient 复核（sql/exp05/verify_*.sql），之后执行 bash scripts/clean_copies.sh");
            } else {
                for (String t : new String[] {"e05_fk_child", "e05_fk_parent", "e05_batch", "e05_customer"}) {
                    exec(x, "DROP TABLE IF EXISTS " + t);
                }
            }
            query(x, 10, false, "SELECT table_name FROM information_schema.TABLES WHERE table_schema = DATABASE() "
                    + "AND table_name LIKE 'e05%' ORDER BY table_name");
        } catch (SQLException e) {
            p("!! 收尾失败：%s", SqlErrors.describe(e));
        }
    }

    private static void restoreSessions() {
        for (Connection cn : new Connection[] {c, v}) {
            if (cn == null) {
                continue;
            }
            safeRollback(cn);
            try {
                cn.setAutoCommit(true);
                cn.setTransactionIsolation(Connection.TRANSACTION_READ_COMMITTED);
            } catch (SQLException ignored) {
                // 恢复尽力而为
            }
        }
    }

    private static void safeRollback(Connection cn) {
        try {
            if (!cn.getAutoCommit()) {
                cn.rollback();
            }
        } catch (SQLException ignored) {
            // 牺牲者的事务已被服务端回滚，再 rollback 可能报错，忽略
        }
    }

    private static void sleep(long ms) {
        try {
            Thread.sleep(ms);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    private static String iso(int level) {
        return switch (level) {
            case Connection.TRANSACTION_NONE -> "NONE";
            case Connection.TRANSACTION_READ_UNCOMMITTED -> "READ_UNCOMMITTED";
            case Connection.TRANSACTION_READ_COMMITTED -> "READ_COMMITTED";
            case Connection.TRANSACTION_REPEATABLE_READ -> "REPEATABLE_READ";
            case Connection.TRANSACTION_SERIALIZABLE -> "SERIALIZABLE";
            default -> "未知(" + level + ")";
        };
    }

    private static void bind(PreparedStatement ps, Object... params) throws SQLException {
        for (int i = 0; i < params.length; i++) {
            Object o = params[i];
            if (o instanceof LocalDate d) {
                ps.setDate(i + 1, java.sql.Date.valueOf(d));
            } else {
                ps.setObject(i + 1, o);
            }
        }
    }

    private static void exec(Connection cn, String sql) throws SQLException {
        exec(cn, sql, true);
    }

    private static void exec(Connection cn, String sql, boolean print) throws SQLException {
        long t = System.nanoTime();
        try (Statement st = cn.createStatement()) {
            st.execute(sql);
        }
        if (print) {
            p("SQL : %s  → 成功，%s", sql, Out.ms(System.nanoTime() - t));
        }
    }

    private static int update(Connection cn, String sql, Object... params) throws SQLException {
        Out.sql(sql, params);
        try (PreparedStatement ps = cn.prepareStatement(sql)) {
            bind(ps, params);
            long t = System.nanoTime();
            int n = ps.executeUpdate();
            p("影响行数: %d | 耗时: %s", n, Out.ms(System.nanoTime() - t));
            return n;
        }
    }

    private static int query(Connection cn, int maxRows, boolean types, String sql, Object... params) throws SQLException {
        Out.sql(sql, params);
        try (PreparedStatement ps = cn.prepareStatement(sql)) {
            bind(ps, params);
            long t = System.nanoTime();
            try (ResultSet rs = ps.executeQuery()) {
                int n = Out.table(rs, maxRows, types);
                p("耗时: %s", Out.ms(System.nanoTime() - t));
                return n;
            }
        }
    }

    private static List<Object> row(Connection cn, String sql, Object... params) throws SQLException {
        try (PreparedStatement ps = cn.prepareStatement(sql)) {
            bind(ps, params);
            try (ResultSet rs = ps.executeQuery()) {
                if (!rs.next()) {
                    return null;
                }
                List<Object> r = new ArrayList<>();
                for (int i = 1; i <= rs.getMetaData().getColumnCount(); i++) {
                    r.add(rs.getObject(i));
                }
                return r;
            }
        }
    }

    private static Object scalar(Connection cn, String sql, Object... params) throws SQLException {
        List<Object> r = row(cn, sql, params);
        return r == null ? null : r.get(0);
    }
}

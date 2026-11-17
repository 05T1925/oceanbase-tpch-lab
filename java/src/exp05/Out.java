package exp05;

import java.sql.JDBCType;
import java.sql.ResultSet;
import java.sql.ResultSetMetaData;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** 控制台输出：分节标题、SQL 与参数、结果集表格、耗时、机读汇总行（供驱动对照脚本解析）。 */
public final class Out {
    private static final Map<String, String> SUMMARY = new LinkedHashMap<>();

    private Out() {
    }

    public static void p(String fmt, Object... args) {
        System.out.println(args.length == 0 ? fmt : String.format(fmt, args));
    }

    public static void section(String id, String title) {
        System.out.println();
        System.out.println("==== [" + id + "] " + title + " ====");
    }

    public static void sub(String title) {
        System.out.println();
        System.out.println("---- " + title);
    }

    public static void sql(String sql, Object... params) {
        System.out.println("SQL : " + sql);
        if (params.length > 0) {
            System.out.println("参数: " + Arrays.toString(params));
        }
    }

    public static String ms(long nanos) {
        return String.format("%.3f ms", nanos / 1e6);
    }

    /** 逐行回调（读完全部行时用于在 Java 端累计校验和）。 */
    public interface RowFn {
        void accept(ResultSet rs) throws SQLException;
    }

    public static int table(ResultSet rs, int maxRows, boolean showTypes) throws SQLException {
        return table(rs, maxRows, showTypes, null);
    }

    /** 打印结果集：列名、JDBC 类型（可选）、前 maxRows 行；返回总行数（读完全部行）。 */
    public static int table(ResultSet rs, int maxRows, boolean showTypes, RowFn each) throws SQLException {
        ResultSetMetaData md = rs.getMetaData();
        int n = md.getColumnCount();
        if (showTypes) {
            System.out.println("ResultSetMetaData（列标签 | 数据库类型 | JDBC 类型 | 精度,小数位 | Java 类）：");
            for (int i = 1; i <= n; i++) {
                String jdbc;
                try {
                    jdbc = JDBCType.valueOf(md.getColumnType(i)).getName();
                } catch (IllegalArgumentException ex) {
                    jdbc = String.valueOf(md.getColumnType(i));
                }
                System.out.printf("  %-14s | %-10s | %-9s | %d,%d | %s%n", md.getColumnLabel(i), md.getColumnTypeName(i),
                        jdbc, md.getPrecision(i), md.getScale(i), md.getColumnClassName(i));
            }
        }
        List<String> header = new ArrayList<>();
        for (int i = 1; i <= n; i++) {
            header.add(md.getColumnLabel(i));
        }
        System.out.println("| " + String.join(" | ", header) + " |");
        int rows = 0;
        while (rs.next()) {
            rows++;
            if (each != null) {
                each.accept(rs);
            }
            if (rows <= maxRows) {
                List<String> vals = new ArrayList<>();
                for (int i = 1; i <= n; i++) {
                    vals.add(String.valueOf(rs.getObject(i)));
                }
                System.out.println("| " + String.join(" | ", vals) + " |");
            }
        }
        if (rows > maxRows) {
            System.out.println("| …（只显示前 " + maxRows + " 行） |");
        }
        System.out.println("行数: " + rows);
        return rows;
    }

    /** 记录一条机读汇总（同时打印），格式：SUMMARY|key|value。 */
    public static void summary(String key, Object value) {
        String v = String.valueOf(value).replace('\n', ' ').replace('|', '/');
        SUMMARY.put(key, v);
        System.out.println("SUMMARY|" + key + "|" + v);
    }

    public static void dumpSummary() {
        System.out.println();
        System.out.println("==== [5.9] 机读汇总（驱动对照脚本解析本节） ====");
        for (Map.Entry<String, String> e : SUMMARY.entrySet()) {
            System.out.println("SUMMARY|" + e.getKey() + "|" + e.getValue());
        }
    }
}

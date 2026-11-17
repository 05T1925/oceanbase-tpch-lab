package exp05;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.Properties;

/**
 * 连接参数（读 java/db.properties）与建连。
 * 两个驱动只在 URL 前缀上不同：jdbc:mysql:// 交给 MySQL Connector/J，jdbc:oceanbase:// 交给 OceanBase Connector/J。
 * 不调用 Class.forName：JDBC 4.0 起，DriverManager 用 ServiceLoader 读取 jar 中
 * META-INF/services/java.sql.Driver，驱动类在第一次使用 DriverManager 时自动注册。
 */
public final class Db {
    public final String kind;      // mysql | oceanbase
    public final String host;
    public final int port;
    public final String database;
    public final String user;
    private final String password;
    private final String params;

    private Db(String kind, Properties p) {
        if (!kind.equals("mysql") && !kind.equals("oceanbase")) {
            throw new IllegalArgumentException("驱动只能是 mysql 或 oceanbase：" + kind);
        }
        this.kind = kind;
        this.host = p.getProperty("host", "127.0.0.1");
        this.port = Integer.parseInt(p.getProperty("port", "2881"));
        this.database = p.getProperty("database");
        this.user = p.getProperty("user");
        this.password = p.getProperty("password");
        this.params = p.getProperty("params", "");
    }

    /** 读取配置文件；路径由 -Dexp05.props 指定（run.sh 传入），默认当前目录下 db.properties。 */
    public static Db load(String kind) throws IOException {
        Path file = Path.of(System.getProperty("exp05.props", "db.properties"));
        Properties p = new Properties();
        try (InputStream in = Files.newInputStream(file)) {
            p.load(in);
        }
        return new Db(kind, p);
    }

    public String prefix() {
        return kind.equals("mysql") ? "jdbc:mysql://" : "jdbc:oceanbase://";
    }

    /** 组装 URL；extra 为额外的 URL 参数（如 rewriteBatchedStatements=true），可为空串。 */
    public String url(String database, String extra) {
        StringBuilder sb = new StringBuilder(prefix()).append(host).append(':').append(port).append('/').append(database);
        String q = params;
        if (extra != null && !extra.isEmpty()) {
            q = q.isEmpty() ? extra : q + "&" + extra;
        }
        if (!q.isEmpty()) {
            sb.append('?').append(q);
        }
        return sb.toString();
    }

    public String url(String extra) {
        return url(database, extra);
    }

    /** 打印用：URL 本身不含密码；若参数里出现 password= 也一并打码。 */
    public static String mask(String url) {
        return url.replaceAll("(?i)(password=)[^&]*", "$1******");
    }

    public String maskedPassword() {
        return password == null || password.isEmpty() ? "(空)" : "******（" + password.length() + " 位，见 db.properties）";
    }

    public Connection open(String extra) throws SQLException {
        return DriverManager.getConnection(url(extra), user, password);
    }

    /** 用指定的库名、用户名、密码建连（演示错误的连接参数时用）。 */
    public Connection openAs(String database, String user, String password) throws SQLException {
        return DriverManager.getConnection(url(database, ""), user, password);
    }

    public String password() {
        return password;
    }
}

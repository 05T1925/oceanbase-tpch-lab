package OceanBase;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;

// 指导书 05 §2.1.3.2 示例程序的原样复制（用于实测其中的问题，见 java/guide/run_guide.sh 与 notes/exp05.md 附 A）。
// 只改了标 [改] 的 4 处：URL、用户名、密码、表名改为"系统属性优先、缺省值 = 指导书原值"，
// 这样同一份代码既能按指导书原样运行，也能用 -D 参数指向本实验环境，而不必改业务逻辑。
public class OceanBase {
    static final String URL = System.getProperty("ob.url", "jdbc:mysql://127.0.0.1:2881/tpc");   // [改] 原值 "jdbc:mysql://127.0.0.1:2881/tpc"
    static final String USER = System.getProperty("ob.user", "root");                            // [改] 原值 "root"
    static final String PASSWORD = System.getProperty("ob.password", "12345678");                // [改] 原值 "12345678"
    static final String TABLE = System.getProperty("ob.table", "customer_t1");                   // [改] 原值 customer_t1

    // 创建数据库连接
    public static Connection GetConnection(String username, String password) {
        try {
            Class.forName("com.mysql.jdbc.Driver");
            String sourceURL = URL;
            Connection conn = DriverManager.getConnection(sourceURL, username, password);
            System.out.println(conn.getAutoCommit());
            return conn;
        } catch (Exception e) {
            e.printStackTrace();
            return null;
        }
    }

    // 新建表 customer_t1
    public static void CreateTable(Connection conn, Statement sm) {
        try {
            // 新建表
            sm.executeUpdate(
                    "create table " + TABLE + " (c_customer_sk integer, c_customer_name varchar(32))");
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    // 插入数据
    public static void InsertData(Connection conn, Statement sm) {
        try {
            sm.executeUpdate("insert into " + TABLE + " values (1,1)");
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    // 更新数据
    public static void UpdateData(Connection conn, Statement sm) {
        try {
            sm.executeUpdate(
                    "update " + TABLE + " set c_customer_name = 'new data' where c_customer_sk = 1");
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    // 查询数据, 并输出结果
    public static void PrintData(Connection conn, Statement sm) {
        try {
            ResultSet rs = sm.executeQuery("select * from " + TABLE);
            while (rs.next()) {
                String name = rs.getString("c_customer_name");
                String id = rs.getString("c_customer_sk");
                System.out.println("name: " + name + " id: " + id);
            }
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    private static Statement newStatement(Connection conn) {
        try {
            Statement sm = conn.createStatement();
            return sm;
        } catch (Exception e) {
            e.printStackTrace();
            return null;
        }
    }

    public static void main(String[] args) {
        try {
            Connection connection = GetConnection(USER, PASSWORD);   // [改] 原为 GetConnection("root", "12345678")
            Statement sm = newStatement(connection);
            // 创建表
            CreateTable(connection, sm);
            // 插入数据
            InsertData(connection, sm);
            // 更新数据
            UpdateData(connection, sm);
            // 打印数据
            PrintData(connection, sm);
            // 关闭连接
            connection.close();
        } catch (Exception e) {
            e.printStackTrace();
        }
    }
}

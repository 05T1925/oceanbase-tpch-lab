package exp05;

import java.sql.SQLException;
import java.sql.SQLTimeoutException;

/**
 * 按 ErrorCode（为主）+ SQLState（为辅）给 SQLException 分类。
 * 不按异常类名判断：同一个 OB 错误码在两个驱动里会被包装成不同的异常类
 * （例如 3819 在 Connector/J 是普通 SQLException，在 OceanBase 驱动是 SQLTransientConnectionException）。
 * ErrorCode 来自服务端，两个驱动一致；SQLState 大多一致，但 Connector/J 会按自己的映射表改写一部分
 * （实测 1205、1213 在 Connector/J 是 40001，在 OceanBase 驱动是服务端原样的 HY000），所以以 ErrorCode 为主。
 * 影响范围依据第 9 章（notes/exp09.md 总表①）在 OB 4.2.1.7 上的实测。
 */
public final class SqlErrors {
    private SqlErrors() {
    }

    /** 影响范围：CLIENT = 驱动端拒绝、未到服务器；STATEMENT = 只撤销这一条语句，事务还在；TRANSACTION = 整个事务已被回滚。 */
    public enum Scope { CLIENT, STATEMENT, TRANSACTION, CONNECTION, UNKNOWN }

    /** 应用该怎么办。 */
    public enum Action {
        FIX_DATA("数据/约束问题：修正数据，不要原样重试；事务仍在，由应用决定提交还是回滚"),
        FIX_SQL("程序错误：修改 SQL 或对象名，重试无意义"),
        RETRY_STATEMENT("语句级：可稍后重试该语句，或回滚整个事务"),
        RETRY_TRANSACTION("回滚并重试整个事务（需要新快照或事务已被系统回滚）"),
        TUNE_TIMEOUT("超时：检查会话超时参数或优化语句；事务仍在"),
        RECONNECT("连接/认证问题：检查连接参数后重连"),
        UNSUPPORTED("服务端不支持该功能：换用支持的写法"),
        UNKNOWN("未归类：记录日志后人工处理");

        public final String advice;

        Action(String advice) {
            this.advice = advice;
        }
    }

    public record Info(String category, Scope scope, Action action) {
        public boolean retryWholeTransaction() {
            return action == Action.RETRY_TRANSACTION;
        }
    }

    public static Info classify(SQLException e) {
        int code = e.getErrorCode();
        String state = e.getSQLState() == null ? "" : e.getSQLState();
        String msg = e.getMessage() == null ? "" : e.getMessage();

        switch (code) {
            case 1062: return new Info("主键/唯一键重复", Scope.STATEMENT, Action.FIX_DATA);
            case 1048: return new Info("NOT NULL 违例", Scope.STATEMENT, Action.FIX_DATA);
            case 1406: return new Info("数据过长", Scope.STATEMENT, Action.FIX_DATA);
            case 1264: case 1366: return new Info("数值越界/类型不符", Scope.STATEMENT, Action.FIX_DATA);
            case 3819: return new Info("CHECK 约束违例", Scope.STATEMENT, Action.FIX_DATA);
            case 1452: return new Info("外键违例（子表无父行）", Scope.STATEMENT, Action.FIX_DATA);
            case 1451: return new Info("外键违例（父行被引用）", Scope.STATEMENT, Action.FIX_DATA);
            case 1064: return new Info("SQL 语法错误（服务端）", Scope.STATEMENT, Action.FIX_SQL);
            case 1146: return new Info("表不存在", Scope.STATEMENT, Action.FIX_SQL);
            case 1054: return new Info("列不存在", Scope.STATEMENT, Action.FIX_SQL);
            case 1049: return new Info("库不存在", Scope.CONNECTION, Action.RECONNECT);
            case 1045: return new Info("认证失败", Scope.CONNECTION, Action.RECONNECT);
            case 1235: return new Info("服务端不支持", Scope.STATEMENT, Action.UNSUPPORTED);
            case 1205: return new Info("锁等待超时", Scope.STATEMENT, Action.RETRY_STATEMENT);
            case 1213: return new Info("死锁（本事务被选为牺牲者）", Scope.TRANSACTION, Action.RETRY_TRANSACTION);
            case 6235: return new Info("RR 写冲突（快照后该行已被他人修改）", Scope.STATEMENT, Action.RETRY_TRANSACTION);
            case 6002: return new Info("事务已被回滚", Scope.TRANSACTION, Action.RETRY_TRANSACTION);
            case 1317: return new Info("查询被中断（超时取消）", Scope.STATEMENT, Action.TUNE_TIMEOUT);
            case 4012:
                if (msg.contains("Transaction timeout")) {
                    return new Info("事务超时", Scope.TRANSACTION, Action.RETRY_TRANSACTION);
                }
                return new Info("语句超时（ob_query_timeout）", Scope.STATEMENT, Action.TUNE_TIMEOUT);
            default:
                break;
        }
        if (state.equals("02000")) {
            return new Info("应用层检查失败（影响行数为 0）", Scope.STATEMENT, Action.FIX_DATA);
        }
        if (state.startsWith("08")) {
            return new Info("连接异常", Scope.CONNECTION, Action.RECONNECT);
        }
        if (e instanceof SQLTimeoutException || state.startsWith("S1T0") || state.equals("70100")) {
            return new Info("驱动端超时取消（setQueryTimeout）", Scope.STATEMENT, Action.TUNE_TIMEOUT);
        }
        if (code == 0 || code == -1) {
            return new Info("驱动端拒绝（未发到服务器）", Scope.CLIENT, Action.FIX_SQL);
        }
        if (state.startsWith("23")) {
            return new Info("完整性约束违例", Scope.STATEMENT, Action.FIX_DATA);
        }
        if (state.startsWith("42")) {
            return new Info("语法或访问规则错误", Scope.STATEMENT, Action.FIX_SQL);
        }
        return new Info("未归类", Scope.UNKNOWN, Action.UNKNOWN);
    }

    /** 一行描述：异常类 / SQLState / ErrorCode / 分类 / 范围 / 建议 / 消息。 */
    public static String describe(SQLException e) {
        Info i = classify(e);
        return String.format("异常类=%s | SQLState=%s | ErrorCode=%d | 分类=%s | 范围=%s | 建议=%s%n      Message=%s",
                e.getClass().getName(), e.getSQLState(), e.getErrorCode(), i.category(), i.scope(), i.action().advice,
                oneLine(e.getMessage()));
    }

    public static String oneLine(String s) {
        if (s == null) {
            return "null";
        }
        String t = s.replace('\n', ' ').replace('\r', ' ');
        return t.length() > 220 ? t.substring(0, 220) + "…" : t;
    }
}

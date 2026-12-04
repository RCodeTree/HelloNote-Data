针对 MySQL 8.4 单库场景，下面是完整且可直接执行的用户管理 SQL 模板。

在写具体语句前，需要先明确 **MySQL 8.4 的两个关键变化**，它们直接影响运维脚本的写法：

1. **`mysql_native_password` 默认被禁用**。从 MySQL 8.4.0 开始，已弃用的 `mysql_native_password` 认证插件**默认不再启用**，创建用户时不指定认证插件，会使用默认的 `caching_sha2_password`。如果某个旧客户端确实需要 `mysql_native_password`，需要先在服务端显式启用该插件，然后创建用户时用 `IDENTIFIED WITH mysql_native_password BY '...'` 指定。
2. **建人和授权必须分开**。`GRANT ... IDENTIFIED BY ...` 的旧语法已经废弃，标准流程是**先 `CREATE USER`，再 `GRANT`** 权限。另外，**授予权限**和**授予角色**也不能放在同一条 `GRANT` 语句里，必须分开执行。

下面按 **只读账户 → 读写账户 → 运维账户** 三层，给出单库场景的完整 SQL。

---

### 👤 第一层：单库只读账户（报表、监控、只读查询）

```sql
-- 1. 创建用户，host 收紧到业务网段，不要用 '%'
CREATE USER 'app_ro'@'192.168.1.%' IDENTIFIED BY 'Replace_This_Strong_Pwd_123!';

-- 2. 授予目标库的 SELECT 权限
GRANT SELECT ON `你的库名`.* TO 'app_ro'@'192.168.1.%';

-- 3. 强制 SSL 加密连接（推荐，远程连接时尤其重要）
ALTER USER 'app_ro'@'192.168.1.%' REQUIRE SSL;
```

`你的库名.*` 表示该库下的所有表，**包括未来新建的表**，权限会自动覆盖，不需要每次加表后补授权。

---

### 👥 第二层：单库读写账户（应用运行账户，不含 DDL）

这是业务进程日常连接数据库使用的账户，**只给 DML 权限，不给任何 `CREATE / ALTER / DROP`**。

```sql
CREATE USER 'app_rw'@'192.168.1.%' IDENTIFIED BY 'Replace_This_Strong_Pwd_456!';

GRANT SELECT, INSERT, UPDATE, DELETE ON `你的库名`.* TO 'app_rw'@'192.168.1.%';

ALTER USER 'app_rw'@'192.168.1.%' REQUIRE SSL;
```

如果应用中存在**自增主键**，读写账户需要能读取自增值，`SELECT` 权限已经覆盖了这一点，**不需要额外授予 `AUTO_INCREMENT` 相关权限**。

---

### 🛠️ 第三层：单库运维账户（允许库内 DDL 变更）

这个账户只在**人工部署变更窗口**使用，**不要用于应用进程**，也**不要授予 `GRANT OPTION`**，避免权限扩散。

```sql
CREATE USER 'app_ops'@'10.0.0.5' IDENTIFIED BY 'Replace_This_Strong_Pwd_789!';  -- 限定跳板机 IP

GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, DROP, INDEX, REFERENCES
  ON `你的库名`.* TO 'app_ops'@'10.0.0.5';

ALTER USER 'app_ops'@'10.0.0.5' REQUIRE SSL;
```

如果变更过程中确实需要**创建临时表**，可以额外加 `CREATE TEMPORARY TABLES`，但常规应用账户不需要。

---

### 🎭 可选：用角色简化多账户管理

如果同一层权限需要授予**多个用户**，用角色可以把权限集中管理，避免逐人重复 `GRANT`。MySQL 8.4 中角色是权限的命名集合，**新建角色默认处于锁定状态，不能登录**，天然适合作为权限包使用。

```sql
-- 创建角色（角色名不写 host，默认 '%'）
CREATE ROLE 'role_read', 'role_write';

-- 给角色授权：权限 GRANT 带 ON 子句
GRANT SELECT ON `你的库名`.* TO 'role_read';
GRANT SELECT, INSERT, UPDATE, DELETE ON `你的库名`.* TO 'role_write';

-- 把角色授予用户：角色 GRANT 不带 ON 子句
GRANT 'role_read' TO 'app_ro'@'192.168.1.%';
GRANT 'role_write' TO 'app_rw'@'192.168.1.%';

-- ⚠️ 关键一步：授予角色后必须激活，否则用户登录后角色默认不生效
SET DEFAULT ROLE 'role_read' TO 'app_ro'@'192.168.1.%';
SET DEFAULT ROLE 'role_write' TO 'app_rw'@'192.168.1.%';
```

**最容易踩的坑**：`GRANT 'role' TO user` 只是“授予”，**并不自动激活**。如果没有执行 `SET DEFAULT ROLE`，用户登录后 `CURRENT_ROLE()` 返回 `NONE`，权限实际不生效。生产环境建议显式执行 `SET DEFAULT ROLE`，而不是依赖 `activate_all_roles_on_login` 全局自动激活。

---

### 🔍 权限复核

```sql
-- 查看某个用户的直接权限（以及已授予的角色）
SHOW GRANTS FOR 'app_rw'@'192.168.1.%';

-- 如果使用了角色，同时查看角色自身的权限
SHOW GRANTS FOR 'role_write';

-- 确认当前连接身份，排查 host 匹配问题
SELECT CURRENT_USER();
```

`SHOW GRANTS` 显示的 `GRANT USAGE ON *.*` 表示“账户可登录但无任何权限”，这是 MySQL 的正常表现，**不代表授权失败**。

---

### 🗑️ 安全删除用户

MySQL 8.4 的 `DROP USER` 本身就会移除权限，但运维脚本中保留显式 `REVOKE` 的步骤，意图更清晰，也便于审计。`REVOKE` 支持 `IF EXISTS` 和 `IGNORE UNKNOWN USER` 选项，可以在自动化脚本中减少因账户已不存在而报错中断的情况。

**普通用户的删除流程：**

```sql
-- 1. 回收库级权限
REVOKE SELECT, INSERT, UPDATE, DELETE ON `你的库名`.* FROM 'app_rw'@'192.168.1.%';

-- 2. 删除用户
DROP USER IF EXISTS 'app_rw'@'192.168.1.%';
```

**如果使用了角色，还需要从用户身上回收角色：**

```sql
REVOKE 'role_write' FROM 'app_rw'@'192.168.1.%';
DROP USER IF EXISTS 'app_rw'@'192.168.1.%';
```

**运维账户的删除（权限集更广）：**

```sql
REVOKE SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, DROP, INDEX, REFERENCES
  ON `你的库名`.* FROM 'app_ops'@'10.0.0.5';
DROP USER IF EXISTS 'app_ops'@'10.0.0.5';
```

---

### ⚠️ 关于 `mysql_native_password` 的特别说明

如果你的环境中存在**旧版客户端**（如某些老版本驱动、旧版 Navicat 等）无法连接 `caching_sha2_password` 账户，才需要考虑启用 `mysql_native_password`。正确的做法是**仅在必要时临时启用**，并为特定账户指定该插件：

```sql
-- 临时启用插件（需修改 my.cnf 或在运行时启用，重启后失效）
-- 运行时启用（不推荐长期使用）：
INSTALL PLUGIN mysql_native_password SONAME 'mysql_native_password.so';  -- 仅作示意，实际取决于安装方式

-- 创建使用旧插件的用户
CREATE USER 'legacy_user'@'10.0.0.%'
  IDENTIFIED WITH mysql_native_password BY 'Replace_This_Strong_Pwd_000!';
```

**生产环境不建议**为了兼容旧客户端而全局重新启用 `mysql_native_password`，优先推动客户端升级到支持 `caching_sha2_password` 的版本。如果必须保留旧账户，应仅限于极少数确有需要的账户，并严格限制其 `host` 来源。

---

### 📋 收尾检查清单

1. **host 收紧**：所有账户的 `host` 限定到业务网段或跳板机 IP，**不要用 `%`**；`'app'@'localhost'` 和 `'app'@'%'` 是两个完全独立的账户，密码和权限互不相干。
2. **应用不用运维账户**：`app_rw` 永远不授予 DDL 权限，`app_ops` 只在人工变更窗口使用。
3. **角色必须激活**：如果用了角色，`SET DEFAULT ROLE` 不可省略，否则授权等于没做。
4. **强制 SSL**：远程连接账户建议加 `REQUIRE SSL`，尤其是只读账户和运维账户。
5. **删除前先回收**：自动化脚本中优先使用 `DROP USER IF EXISTS`，配合显式 `REVOKE`，避免因账户残留导致权限审计混乱。
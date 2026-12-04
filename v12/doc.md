# V12 — 平台初期最后一版 SQL（用户角色 + 开发者账号）

> 本版是 `sql/` 里面向**平台初期部署**的最终一版 SQL，只动了 `users` 表，不新增表、不改其它表。
> 目标：给用户表加一个「角色标识」字段，区分开发者本人与普通用户，为后续平台更新时的权限管理留扩展位。

---

## 1. 相对 V11 改了什么

| 变更 | 说明 |
| --- | --- |
| `users` 新增 `role` 字段 | `VARCHAR(16) NOT NULL DEFAULT 'user'`，取值 `admin` / `user` |
| 播种开发者账号 `rong` | `role=admin`，密码暂不设置（占位串，不可登录） |
| 普通用户 | `role` 默认 `user`，无额外权限 |

其余 12 张表结构与 V11 完全一致。

---

## 2. `role` 字段约定

| 取值 | 含义 | 谁能是 |
| --- | --- | --- |
| `admin` | 管理员（开发者本人） | 仅 `rong`（手工指定） |
| `user` | 普通用户（默认） | 所有注册用户 / 既有旧数据回填 |

设计意图：

- 注册流程（后端 `POST /auth/register`）不改，新用户一律落到默认 `user`，天然只有普通权限。
- 后续平台更新时，凡是需要「开发者专属 / 后台管理」的能力，都用 `role='admin'` 判断，不用再改表结构。
- 用 `VARCHAR` 而非 `BOOLEAN is_admin`，是为了将来能平滑扩展出 `moderator`、`banned` 等更多角色，不需要再次 `ALTER`。

---

## 3. 开发者账号 `rong`

| 字段 | 值 |
| --- | --- |
| `username` | `rong` |
| `display_name` | `Rong` |
| `email` | `admin@hello-note.local`（内部占位，可按需改） |
| `role` | `admin` |
| `is_active` | `TRUE` |
| `password_hash` | `__PENDING__`（占位串，**无法登录**） |

> 密码按要求「先不给」。`__PENDING__` 不满足后端 `pbkdf2_sha256$<iter>$<salt>$<hash>` 格式，
> 登录校验会直接判失败，因此该账号在设置真实密码前无法登录，安全。

### 部署后设置密码

在后端项目目录用项目自己的哈希函数生成哈希，再更新数据库：

```bash
cd HelloNote-Backend
.venv/Scripts/python.exe -c "from app.core.security import hash_password; print(hash_password('你的密码'))"
```

拿到形如 `pbkdf2_sha256$100000$...$...` 的串后执行：

```sql
UPDATE hello_note.users
SET password_hash = '<上面生成的串>'
WHERE username = 'rong';
```

---

## 4. 怎么用这份 SQL

| 场景 | 做法 |
| --- | --- |
| 已有 V11 库，升级 | `mysql -u root -p < sql_v12.sql`（只跑第一部分，幂等，可重复执行） |
| 从零建库 | 打开 `sql_v12.sql` 第二部分，整段去掉行首 `-- ` 后执行（建 13 张表 + 播种 rong） |

---

## 5. 备注（部署相关）

- 本版仅交付 SQL；后端 ORM 模型（`app/models/user.py`）目前尚未映射 `role`，如需在代码里做权限判断，再补「ORM 字段 + schema + 鉴权依赖」三处对齐即可，不影响本 SQL 先行部署。
- `role` 字段对既有数据（如演示账号 `demo`）自动回填为 `user`，不会误升级任何普通用户。
- 生产环境请务必关闭演示账号播种（`SEED_DEMO_USER=false`）并替换 `JWT_SECRET`。

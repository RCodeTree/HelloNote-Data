# Hello!Note 数据库脚本（V1 ~ V12）

本目录是 Hello!Note 数据库结构的唯一正式来源，包含从零建库的 `init.sql`、V1～V12 的增量迁移脚本，以及 MySQL 权限管理参考文档。当前最终结构为 **V12，共 13 张表**。

## 目录结构

```text
sql/v1/
├── init.sql              # 从零建库脚本（V12 最终结构）
├── DCL权限管理.md         # MySQL 8.4 用户与权限管理模板
├── v1/  sql_v1.sql  doc.md
├── v2/  sql_v2.sql  doc.md
├── v3/  sql_v3.sql  doc.md
├── v4/  sql_v4.sql
├── v5/  sql_v5.sql
├── v6/  sql_v6.sql
├── v7/  sql_v7.sql
├── v8/  sql_v8.sql
├── v9/  sql_v9.sql
├── v10/ sql_v10.sql
├── v11/ sql_v11.sql
└── v12/ sql_v12.sql  doc.md
```

每个 `vN/sql_vN.sql` 统一分三段：

1. **第一部分（活动）**：在上一版库上执行的增量升级 SQL，这是日常升级只执行的部分；
2. **第二部分（注释状态）**：该版本从零建库的完整结构，需要时去掉注释使用；
3. **第三部分（注释状态）**：升级后的验证查询。

`v1`、`v2`、`v3`、`v12` 另附 `doc.md` 说明设计背景；V4～V11 的说明写在 SQL 文件头注释中。

## 版本演进

| 版本 | 变更摘要 |
| --- | --- |
| V1 | 初始建库 `hello_note`，建立 users / notes / tags / note_tags / attachments 共 5 表 |
| V2 | `notes` 新增 `format`，区分 markdown / text |
| V3 | 新增 `user_activity` 每日活跃度表，支撑面板日历与热力图 |
| V4 | `users` 新增 `bio` 个人简介 |
| V5 | 新增 `note_comments` / `note_likes` / `friendships` / `conversations` / `messages` 等社交表 |
| V6 | `friendships` 新增备注、隐私、关系类型、亲密度等 4 列；新增 `notifications` |
| V7 | `friendships` 新增 `is_pinned`，支持笔友置顶 |
| V8 | 拆出 `friend_settings`，每个用户对每段关系独立保存设置；含幂等数据迁移 |
| V9 | `friendships` 新增 `request_message`，好友申请可留言 |
| V10 | `notes` 新增 `is_public`，支持公开笔记与广场 |
| V11 | `users` 新增 `last_active_at`，用于笔友在线状态 |
| V12 | `users` 新增 `role`（admin/user），并播种开发者账号 `rong`；平台初期最后一版 |

> 注意：`v10/sql_v10.sql` 与 `v11/sql_v11.sql` 文件头的「V9 变更说明」标题为复制沿用错误，实际变更以文件内「版本演进总览」和第一部分 SQL 为准。

## 执行方式

### 全新数据库

直接执行最终脚本：

```bash
mysql -u root -p < init.sql
```

也可以按顺序执行 `v1/sql_v1.sql` → `v12/sql_v12.sql`（只需执行各文件第一部分），或执行 V12 第二部分去掉注释后的完整建库结构。

`init.sql` 使用 `CREATE DATABASE IF NOT EXISTS`，但建表是裸 `CREATE TABLE`，**只能在空库/首次初始化时执行**，不要在已有数据的库上重跑。

### 已有库升级

按版本号顺序执行缺失版本的 `sql_vN.sql` 第一部分：

```bash
mysql -u root -p hello_note < v12/sql_v12.sql
```

升级段设计为幂等：加列前通过 `information_schema.COLUMNS` 判断，建表使用 `CREATE TABLE IF NOT EXISTS`，数据写入使用 `WHERE NOT EXISTS` 判重，因此重复执行通常是安全的。即便如此，生产环境执行前仍应先备份。

本目录**没有独立的回滚脚本**；如需回退结构，必须手工编写 DROP/UPDATE 语句。

## 表清单（V12）

| 表 | 引入/变更版本 | 用途 |
| --- | --- | --- |
| `users` | V1；V4 +bio；V11 +last_active_at；V12 +role | 用户账号 |
| `notes` | V1；V2 +format；V10 +is_public | 笔记 |
| `tags` | V1 | 标签 |
| `note_tags` | V1 | 笔记与标签多对多关联 |
| `attachments` | V1 | 附件（预留，应用层暂未实现） |
| `user_activity` | V3 | 每日活跃度统计 |
| `note_comments` | V5 | 评论与回复（自关联） |
| `note_likes` | V5 | 点赞（一人一赞） |
| `friendships` | V5；V6 +4 列；V7 +is_pinned；V9 +request_message | 笔友关系 |
| `friend_settings` | V8 | 笔友关系的个人设置 |
| `conversations` | V5 | 会话 |
| `messages` | V5 | 聊天消息 |
| `notifications` | V6 | 通知 |

## 初始账号

`init.sql` 会插入一个开发者账号 `rong`（email `admin@hello-note.local`，`role='admin'`），其 `password_hash` 为占位值 `__PENDING__`，**插入后无法登录**。需要按 `v12/doc.md` 的说明生成真实密码哈希并更新该行，同时设置 `JWT_SECRET` 后再启动服务。

## 与后端启动自愈的关系

后端 `app/main.py` 在启动时会执行一组 `_ensure_*` 防御性自愈逻辑（`checkfirst` 建表、`information_schema` 判重后加列），覆盖 V3～V11 的多数变更，用于避免开发库漏跑迁移导致 ORM 查询报错。它**不能替代正式迁移**，且**不覆盖 V12 的 `users.role` 列与开发者账号**，这两项必须通过 `init.sql` 或 `v12/sql_v12.sql` 落地。

## 权限管理

`DCL权限管理.md` 提供 MySQL 8.4 单库场景的 DCL 模板：只读、读写、运维三层账号，`CREATE USER` 与 `GRANT` 分离的写法，SSL 要求，以及回收权限与删除用户的命令。按最小权限原则，生产应用不要直接使用 root 账号。

-- ============================================================
-- Hello!Note 数据库初始化脚本（从零建库）
-- 目标库：hello_note（MySQL 8.0+）
-- 字符集：utf8mb4 / utf8mb4_0900_ai_ci
-- 引擎：InnoDB
-- 结构版本：V12（平台初期最终结构，13 张表）
-- 内容：13 张表完整结构 + 开发者账号 rong（role=admin，密码待设）
--
-- 执行方式：
--   mysql -u root -p < init.sql
--
-- 说明：
--   本脚本等价于按顺序执行 sql/v1 ~ v11 的最终结果 + v12 的 role 字段与开发者账号；
--   新库直接执行本文件即可，无需再按版本逐个跑。
-- ============================================================

CREATE DATABASE IF NOT EXISTS hello_note
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_0900_ai_ci;

USE hello_note;


-- ==========================================
-- 1. users  用户表
--    V1 建表；V4 新增 bio；V11 新增 last_active_at；V12 新增 role。
--    密码只存哈希，永不存明文。
-- ==========================================

CREATE TABLE users (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '用户 ID（自增主键）',

    email VARCHAR(255) NOT NULL COMMENT '邮箱，唯一，可用于登录',
    password_hash VARCHAR(255) NOT NULL COMMENT '密码哈希（pbkdf2_sha256），不存明文',
    display_name VARCHAR(100) NOT NULL COMMENT '昵称，个人中心可修改',
    username VARCHAR(50) NOT NULL COMMENT '用户名，唯一，注册后不可修改',
    avatar_url VARCHAR(500) NULL COMMENT '头像地址：emoji / 外链 / 本地 /uploads/avatars/*',

    bio VARCHAR(500) NULL COMMENT '个人简介',

    is_active BOOLEAN NOT NULL DEFAULT TRUE COMMENT '账号启用状态',

    role VARCHAR(16) NOT NULL DEFAULT 'user' COMMENT '角色标识：admin 管理员（开发者）/ user 普通用户（默认）',

    last_active_at DATETIME NULL COMMENT '最后活跃时间',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',

    UNIQUE KEY uk_users_username (username),
    UNIQUE KEY uk_users_email (email)
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='用户表';


-- ==========================================
-- 2. notes  笔记表
--    V1 建表；V2 新增 format；V10 新增 is_public。
--    硬删除：删除后不保留记录，历史活跃度由 user_activity 独立累计。
-- ==========================================

CREATE TABLE notes (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '笔记 ID',

    user_id BIGINT UNSIGNED NOT NULL COMMENT '所属用户 ID',

    title VARCHAR(255) NOT NULL COMMENT '标题',
    content LONGTEXT NOT NULL COMMENT '正文（markdown 或纯文本）',
    format VARCHAR(16) NOT NULL DEFAULT 'markdown' COMMENT '内容格式：markdown / text',

    is_pinned BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否置顶',
    is_public BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否公开笔记',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',

    KEY idx_notes_user_id (user_id),
    KEY idx_notes_created_at (created_at),

    CONSTRAINT fk_notes_users
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='笔记表';


-- ==========================================
-- 3. tags  标签表
-- ==========================================

CREATE TABLE tags (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '标签 ID',

    user_id BIGINT UNSIGNED NOT NULL COMMENT '所属用户 ID',

    name VARCHAR(50) NOT NULL COMMENT '标签名（同用户内唯一）',
    color VARCHAR(20) NULL COMMENT '标签颜色（如 #9A8052）',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',

    UNIQUE KEY uk_tags_user_name (user_id, name),
    KEY idx_tags_user_id (user_id),

    CONSTRAINT fk_tags_users
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='标签表';


-- ==========================================
-- 4. note_tags  笔记-标签关联表（多对多）
-- ==========================================

CREATE TABLE note_tags (
    note_id BIGINT UNSIGNED NOT NULL COMMENT '笔记 ID',
    tag_id BIGINT UNSIGNED NOT NULL COMMENT '标签 ID',

    PRIMARY KEY (note_id, tag_id),

    KEY idx_note_tags_tag_id (tag_id),

    CONSTRAINT fk_note_tags_notes
        FOREIGN KEY (note_id)
        REFERENCES notes(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_note_tags_tags
        FOREIGN KEY (tag_id)
        REFERENCES tags(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='笔记-标签关联表';


-- ==========================================
-- 5. attachments  附件表（预留，应用层尚未实现）
-- ==========================================

CREATE TABLE attachments (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '附件 ID',

    note_id BIGINT UNSIGNED NOT NULL COMMENT '所属笔记 ID',

    original_filename VARCHAR(255) NOT NULL COMMENT '原始文件名',
    storage_key VARCHAR(500) NOT NULL COMMENT '存储键（全局唯一）',
    storage_provider VARCHAR(30) NOT NULL DEFAULT 'local' COMMENT '存储提供方：local 等',

    mime_type VARCHAR(100) NULL COMMENT 'MIME 类型',
    size_bytes BIGINT UNSIGNED NOT NULL COMMENT '文件字节数',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',

    UNIQUE KEY uk_attachments_storage_key (storage_key),
    KEY idx_attachments_note_id (note_id),

    CONSTRAINT fk_attachments_notes
        FOREIGN KEY (note_id)
        REFERENCES notes(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='附件表';


-- ==========================================
-- 6. user_activity  用户每日活跃度（V3 新增）
-- ==========================================

CREATE TABLE user_activity (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '记录 ID',

    user_id BIGINT UNSIGNED NOT NULL COMMENT '用户 ID',
    stat_date DATE NOT NULL COMMENT '业务日（Asia/Shanghai），后端统一计算',

    notes_created INT UNSIGNED NOT NULL DEFAULT 0 COMMENT '当日新增笔记次数',
    notes_updated INT UNSIGNED NOT NULL DEFAULT 0 COMMENT '当日修改笔记次数（含置顶切换）',
    notes_deleted INT UNSIGNED NOT NULL DEFAULT 0 COMMENT '当日删除笔记次数',
    active_seconds INT UNSIGNED NOT NULL DEFAULT 0 COMMENT '当日应用内活跃时长（秒）',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',

    UNIQUE KEY uk_user_activity_user_date (user_id, stat_date),
    KEY idx_user_activity_date (stat_date),

    CONSTRAINT fk_user_activity_users
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='用户每日活跃度（增/改/删点数 + 活跃时长）';


-- ==========================================
-- 7. note_comments  笔记评论表（V5 新增，支持自关联回复）
-- ==========================================

CREATE TABLE note_comments (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '评论 ID（自增主键）',

    note_id BIGINT UNSIGNED NOT NULL COMMENT '所属笔记 ID',
    user_id BIGINT UNSIGNED NOT NULL COMMENT '评论用户 ID',
    parent_id BIGINT UNSIGNED NULL COMMENT '父评论 ID（NULL 表示顶层评论）',
    content VARCHAR(1000) NOT NULL COMMENT '评论内容（最大 1000 字符）',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',

    KEY idx_nc_note (note_id),
    KEY idx_nc_user (user_id),
    KEY idx_nc_parent (parent_id),

    CONSTRAINT fk_nc_notes
        FOREIGN KEY (note_id)
        REFERENCES notes(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_nc_users
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_nc_parent
        FOREIGN KEY (parent_id)
        REFERENCES note_comments(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='笔记评论表（支持自关联回复）';


-- ==========================================
-- 8. note_likes  笔记点赞表（V5 新增，一人一赞）
-- ==========================================

CREATE TABLE note_likes (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '点赞 ID（自增主键）',

    note_id BIGINT UNSIGNED NOT NULL COMMENT '被点赞笔记 ID',
    user_id BIGINT UNSIGNED NOT NULL COMMENT '点赞用户 ID',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',

    UNIQUE KEY uk_note_like (note_id, user_id),
    KEY idx_nl_user (user_id),

    CONSTRAINT fk_nl_notes
        FOREIGN KEY (note_id)
        REFERENCES notes(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_nl_users
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='笔记点赞表（一人一赞）';


-- ==========================================
-- 9. friendships  笔友关系表（V5 新增；V6/V7/V9 加列；V8 拆分出 friend_settings）
-- ==========================================

CREATE TABLE friendships (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '关系 ID（自增主键）',

    requester_id BIGINT UNSIGNED NOT NULL COMMENT '发起方用户 ID',
    addressee_id BIGINT UNSIGNED NOT NULL COMMENT '接收方用户 ID',
    status VARCHAR(16) NOT NULL DEFAULT 'pending' COMMENT 'pending/accepted',

    note VARCHAR(100) NULL COMMENT '好友备注（V8 起统一走 friend_settings）',
    privacy VARCHAR(16) NOT NULL DEFAULT 'all' COMMENT '隐私设置：all/friends/hidden（V8 起统一走 friend_settings）',
    relation_type VARCHAR(32) NOT NULL DEFAULT 'friend' COMMENT '关系类别（V8 起统一走 friend_settings）',
    closeness VARCHAR(16) NOT NULL DEFAULT 'friend' COMMENT '关系程度（V8 起统一走 friend_settings）',
    is_pinned BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否置顶（V8 起统一走 friend_settings）',
    request_message VARCHAR(200) NULL COMMENT '好友申请留言',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',

    UNIQUE KEY uk_friendship (requester_id, addressee_id),
    KEY idx_friend_addressee (addressee_id, status),

    CONSTRAINT fk_friend_requester
        FOREIGN KEY (requester_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_friend_addressee
        FOREIGN KEY (addressee_id)
        REFERENCES users(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='笔友关系表（pending/accepted）';


-- ==========================================
-- 10. friend_settings  笔友个人设置表（V8 新增）
--     每条 friendships 关系对应两行：发起方 / 接收方各自一份。
-- ==========================================

CREATE TABLE friend_settings (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '设置记录 ID（自增主键）',

    friendship_id BIGINT UNSIGNED NOT NULL COMMENT '笔友关系 id（指向 friendships.id）',
    user_id BIGINT UNSIGNED NOT NULL COMMENT '设置所属用户 id（指向 users.id）',

    note VARCHAR(100) NULL COMMENT '该用户对此笔友的备注',
    privacy VARCHAR(16) NOT NULL DEFAULT 'all' COMMENT '隐私设置：all/friends/hidden',
    relation_type VARCHAR(32) NOT NULL DEFAULT 'friend' COMMENT '关系类别',
    closeness VARCHAR(16) NOT NULL DEFAULT 'friend' COMMENT '关系程度',
    is_pinned BOOLEAN NOT NULL DEFAULT FALSE COMMENT '该用户是否置顶此笔友',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',

    UNIQUE KEY uk_fs_pair (friendship_id, user_id),
    KEY idx_fs_user (user_id),

    CONSTRAINT fk_fs_friendship
        FOREIGN KEY (friendship_id)
        REFERENCES friendships(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_fs_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='笔友个人设置表（每个用户对每条笔友关系各一份：备注/隐私/关系/置顶）';


-- ==========================================
-- 11. conversations  聊天会话表（V5 新增）
--     user_low_id < user_high_id（后端归一化排序），保证 A-B 唯一。
-- ==========================================

CREATE TABLE conversations (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '会话 ID（自增主键）',

    user_low_id BIGINT UNSIGNED NOT NULL COMMENT '较小用户 ID（归一化排序后）',
    user_high_id BIGINT UNSIGNED NOT NULL COMMENT '较大用户 ID（归一化排序后）',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',

    UNIQUE KEY uk_conversation_pair (user_low_id, user_high_id),
    KEY idx_conv_low (user_low_id),
    KEY idx_conv_high (user_high_id),

    CONSTRAINT fk_conv_low
        FOREIGN KEY (user_low_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_conv_high
        FOREIGN KEY (user_high_id)
        REFERENCES users(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='聊天会话表（归一化用户对唯一）';


-- ==========================================
-- 12. messages  聊天消息表（V5 新增）
-- ==========================================

CREATE TABLE messages (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '消息 ID（自增主键）',

    conversation_id BIGINT UNSIGNED NOT NULL COMMENT '所属会话 ID',
    sender_id BIGINT UNSIGNED NOT NULL COMMENT '发送者用户 ID',
    content VARCHAR(2000) NOT NULL COMMENT '消息内容（最大 2000 字符）',
    is_read BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否已读',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',

    KEY idx_msg_conversation (conversation_id, created_at),
    KEY idx_msg_sender (sender_id),

    CONSTRAINT fk_msg_conversation
        FOREIGN KEY (conversation_id)
        REFERENCES conversations(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_msg_sender
        FOREIGN KEY (sender_id)
        REFERENCES users(id)
        ON DELETE CASCADE
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='聊天消息表';


-- ==========================================
-- 13. notifications  通知表（V6 新增）
--     统一承载 system/comment/like/friend_request/friend_accept 通知。
-- ==========================================

CREATE TABLE notifications (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY COMMENT '通知 ID（自增主键）',

    user_id BIGINT UNSIGNED NOT NULL COMMENT '接收通知的用户 ID',
    type VARCHAR(24) NOT NULL COMMENT '通知类型：system/comment/like/friend_request/friend_accept',
    actor_id BIGINT UNSIGNED NULL COMMENT '触发通知的用户 ID（NULL 表示系统）',
    content VARCHAR(500) NOT NULL COMMENT '通知内容（最大 500 字符）',
    related_id BIGINT UNSIGNED NULL COMMENT '关联业务对象 ID',
    is_read BOOLEAN NOT NULL DEFAULT FALSE COMMENT '是否已读',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',

    KEY idx_notif_user_read (user_id, is_read),
    KEY idx_notif_created (created_at),

    CONSTRAINT fk_notif_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_notif_actor
        FOREIGN KEY (actor_id)
        REFERENCES users(id)
        ON DELETE SET NULL
) ENGINE=InnoDB
  DEFAULT CHARSET=utf8mb4
  COLLATE=utf8mb4_0900_ai_ci
  COMMENT='通知表（系统/评论/点赞/好友申请/好友接受）';


-- ==========================================
-- 初始数据：开发者账号 rong（role=admin）
-- 密码暂不设置：password_hash 为占位串 '__PENDING__'，无法登录。
-- 部署后生成真实哈希再 UPDATE（见 sql/v12/doc.md 的「部署后设置密码」）。
-- ==========================================

INSERT INTO users (email, password_hash, display_name, username, role, bio, is_active)
SELECT 'admin@hello-note.local', '__PENDING__', 'Rong', 'rong', 'admin', NULL, TRUE
WHERE NOT EXISTS (SELECT 1 FROM users WHERE username = 'rong');


-- ==========================================
-- 初始化完成：13 张表 + 开发者账号 rong 就绪
-- ==========================================

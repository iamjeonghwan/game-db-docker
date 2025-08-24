
/*
  01_schema.sql
  SQL Server 2022 (Linux container) compatible
  Idempotent CREATEs for all base tables, keys, and indexes.
  NOTE:
    - We intentionally AVOID ON DELETE CASCADE on room_connections to prevent multiple cascade paths.
    - Seeds (10_*, 20_*) assume these exact column names.
*/

SET NOCOUNT ON;
SET XACT_ABORT ON;

-----------------------------------------
-- Helper: create schema if needed
-----------------------------------------
IF SCHEMA_ID(N'dbo') IS NULL
    EXEC('CREATE SCHEMA dbo');
GO

/* =====================
   ROOMS
   ===================== */
IF OBJECT_ID(N'dbo.rooms', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.rooms(
        room_id     INT IDENTITY(1,1) CONSTRAINT PK_rooms PRIMARY KEY,
        name        NVARCHAR(100) NOT NULL CONSTRAINT UQ_rooms_name UNIQUE,
        description NVARCHAR(400) NULL,
        is_locked   BIT NOT NULL CONSTRAINT DF_rooms_is_locked DEFAULT(0)
    );
END
GO

/* =====================
   ITEMS
   ===================== */
IF OBJECT_ID(N'dbo.items', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.items(
        item_id        INT IDENTITY(1,1) CONSTRAINT PK_items PRIMARY KEY,
        name           NVARCHAR(100) NOT NULL CONSTRAINT UQ_items_name UNIQUE,
        description    NVARCHAR(400) NULL,
        is_consumable  BIT NOT NULL CONSTRAINT DF_items_is_consumable DEFAULT(1),
        heal_amount    INT NOT NULL CONSTRAINT DF_items_heal DEFAULT(0),
        energy_amount  INT NOT NULL CONSTRAINT DF_items_energy DEFAULT(0)
        -- You can add more effect columns later if needed
    );
END
GO

/* =====================
   ROOM CONNECTIONS
   (directed edges from a room to another)
   ===================== */
IF OBJECT_ID(N'dbo.room_connections', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.room_connections(
        connection_id     INT IDENTITY(1,1) CONSTRAINT PK_room_connections PRIMARY KEY,
        from_room_id      INT NOT NULL,
        to_room_id        INT NOT NULL,
        direction         NVARCHAR(16) NOT NULL,
        is_locked         BIT NOT NULL CONSTRAINT DF_room_conn_is_locked DEFAULT(0),
        required_item_id  INT NULL
    );

    -- FKs without cascade to avoid multiple cascade path errors
    ALTER TABLE dbo.room_connections
      ADD CONSTRAINT FK_room_conn_from_room
          FOREIGN KEY(from_room_id) REFERENCES dbo.rooms(room_id) ON DELETE NO ACTION ON UPDATE NO ACTION,
          CONSTRAINT FK_room_conn_to_room
          FOREIGN KEY(to_room_id)   REFERENCES dbo.rooms(room_id) ON DELETE NO ACTION ON UPDATE NO ACTION;

    ALTER TABLE dbo.room_connections
      ADD CONSTRAINT FK_room_conn_required_item
          FOREIGN KEY(required_item_id) REFERENCES dbo.items(item_id) ON DELETE NO ACTION ON UPDATE NO ACTION;

    -- Direction domain check
    ALTER TABLE dbo.room_connections
      ADD CONSTRAINT CHK_room_conn_direction
          CHECK (LOWER(direction) IN (N'north',N'south',N'east',N'west',N'up',N'down',N'n',N's',N'e',N'w',N'u',N'd'));

END
GO

-- Unique: one outgoing edge per (from_room, direction)
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_room_conn_from_direction' AND object_id = OBJECT_ID(N'dbo.room_connections'))
    CREATE UNIQUE NONCLUSTERED INDEX UX_room_conn_from_direction
      ON dbo.room_connections(from_room_id, direction);
GO

-- Helpful lookup index
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_room_conn_from_to' AND object_id = OBJECT_ID(N'dbo.room_connections'))
    CREATE NONCLUSTERED INDEX IX_room_conn_from_to
      ON dbo.room_connections(from_room_id, to_room_id);
GO

/* =====================
   ROOM ITEMS (items placed in rooms)
   ===================== */
IF OBJECT_ID(N'dbo.room_items', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.room_items(
        room_id   INT NOT NULL,
        item_id   INT NOT NULL,
        quantity  INT NOT NULL CONSTRAINT DF_room_items_qty DEFAULT(1),
        CONSTRAINT PK_room_items PRIMARY KEY(room_id, item_id)
    );

    ALTER TABLE dbo.room_items
      ADD CONSTRAINT FK_room_items_room
          FOREIGN KEY(room_id) REFERENCES dbo.rooms(room_id) ON DELETE NO ACTION ON UPDATE NO ACTION,
          CONSTRAINT FK_room_items_item
          FOREIGN KEY(item_id) REFERENCES dbo.items(item_id) ON DELETE NO ACTION ON UPDATE NO ACTION;
END
GO

/* =====================
   PLAYERS
   ===================== */
IF OBJECT_ID(N'dbo.players', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.players(
        player_id        INT IDENTITY(1,1) CONSTRAINT PK_players PRIMARY KEY,
        username         NVARCHAR(100) NOT NULL CONSTRAINT UQ_players_username UNIQUE,
        current_room_id  INT NULL,
        health           INT NOT NULL CONSTRAINT DF_players_health DEFAULT(100),
        created_at       DATETIME2(0) NOT NULL CONSTRAINT DF_players_created DEFAULT(SYSUTCDATETIME())
    );

    ALTER TABLE dbo.players
      ADD CONSTRAINT FK_players_current_room
          FOREIGN KEY(current_room_id) REFERENCES dbo.rooms(room_id) ON DELETE NO ACTION ON UPDATE NO ACTION;

    -- Health sane range (allow >100 if you want; keep simple minimum 0)
    ALTER TABLE dbo.players
      ADD CONSTRAINT CHK_players_health CHECK (health >= 0);
END
GO

/* =====================
   PLAYER ITEMS (inventory)
   ===================== */
IF OBJECT_ID(N'dbo.player_items', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.player_items(
        player_id INT NOT NULL,
        item_id   INT NOT NULL,
        quantity  INT NOT NULL CONSTRAINT DF_player_items_qty DEFAULT(1),
        CONSTRAINT PK_player_items PRIMARY KEY(player_id, item_id)
    );

    ALTER TABLE dbo.player_items
      ADD CONSTRAINT FK_player_items_player
          FOREIGN KEY(player_id) REFERENCES dbo.players(player_id) ON DELETE NO ACTION ON UPDATE NO ACTION,
          CONSTRAINT FK_player_items_item
          FOREIGN KEY(item_id)   REFERENCES dbo.items(item_id)   ON DELETE NO ACTION ON UPDATE NO ACTION;
END
GO

/* =====================
   ACTION LOG (for history & debugging)
   ===================== */
IF OBJECT_ID(N'dbo.action_log', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.action_log(
        action_id    BIGINT IDENTITY(1,1) CONSTRAINT PK_action_log PRIMARY KEY,
        player_id    INT NOT NULL,
        action_time  DATETIME2(0) NOT NULL CONSTRAINT DF_action_log_time DEFAULT(SYSUTCDATETIME()),
        action       NVARCHAR(64)  NOT NULL,
        details      NVARCHAR(4000) NULL
    );

    ALTER TABLE dbo.action_log
      ADD CONSTRAINT FK_action_log_player
          FOREIGN KEY(player_id) REFERENCES dbo.players(player_id) ON DELETE NO ACTION ON UPDATE NO ACTION;
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_action_log_player_time' AND object_id = OBJECT_ID(N'dbo.action_log'))
    CREATE NONCLUSTERED INDEX IX_action_log_player_time
      ON dbo.action_log(player_id, action_time DESC);
GO

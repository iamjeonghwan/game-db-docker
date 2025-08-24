
/*
  02_procs.sql
  Stored procedures & helper function for the text-dungeon.
  Compatible with 01_schema.sql (SQL Server 2022).

  Error codes (THROW):
    50010 - Invalid direction or no exit that way
    50011 - Door is locked
    50012 - Missing required item
    50013 - No such item here to pick up
    50014 - You don't have that item to use
    50015 - Player not found / invalid
*/

SET NOCOUNT ON;
SET XACT_ABORT ON;

/* =====================================
   Helper scalar function: normalize direction
   Accepts: 'n','s','e','w','u','d' or full words
   Returns: 'north','south','east','west','up','down' or NULL
===================================== */
GO
CREATE OR ALTER FUNCTION dbo.fn_normalize_direction (@dir NVARCHAR(16))
RETURNS NVARCHAR(16)
AS
BEGIN
    DECLARE @d NVARCHAR(16) = LOWER(LTRIM(RTRIM(@dir)));
    IF @d IN (N'n',N'north')  RETURN N'north';
    IF @d IN (N's',N'south')  RETURN N'south';
    IF @d IN (N'e',N'east')   RETURN N'east';
    IF @d IN (N'w',N'west')   RETURN N'west';
    IF @d IN (N'u',N'up')     RETURN N'up';
    IF @d IN (N'd',N'down')   RETURN N'down';
    RETURN NULL;
END
GO

/* =====================================
   Helper: write to action_log
===================================== */
CREATE OR ALTER PROCEDURE dbo.LogAction
    @player_id INT,
    @action    NVARCHAR(64),
    @details   NVARCHAR(4000) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.action_log(player_id, action, details)
    VALUES (@player_id, @action, @details);
END
GO

/* =====================================
   Login or register player
   Returns: one row with player basics and current room
===================================== */
CREATE OR ALTER PROCEDURE dbo.LoginOrRegister
    @username NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @player_id INT;

    SELECT @player_id = p.player_id
    FROM dbo.players AS p
    WHERE p.username = @username;

    IF @player_id IS NULL
    BEGIN
        DECLARE @start_room INT =
        (
            SELECT TOP (1) room_id
            FROM dbo.rooms
            WHERE name = N'Starting Room'
            ORDER BY room_id
        );

        IF @start_room IS NULL
            SELECT @start_room = MIN(room_id) FROM dbo.rooms;

        INSERT INTO dbo.players(username, current_room_id)
        VALUES (@username, @start_room);

        SET @player_id = SCOPE_IDENTITY();
        EXEC dbo.LogAction @player_id, N'login', N'registered';
    END
    ELSE
    BEGIN
        EXEC dbo.LogAction @player_id, N'login', N'login existing';
    END

    SELECT p.player_id,
           p.username,
           p.current_room_id,
           r.name  AS current_room_name,
           p.health
    FROM dbo.players AS p
    LEFT JOIN dbo.rooms AS r ON r.room_id = p.current_room_id
    WHERE p.player_id = @player_id;
END
GO

/* =====================================
   GetStatus: player + room basics
===================================== */
CREATE OR ALTER PROCEDURE dbo.GetStatus
    @player_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.players WHERE player_id = @player_id)
        THROW 50015, N'Player not found', 1;

    SELECT p.player_id,
           p.username,
           p.health,
           p.current_room_id,
           r.name        AS current_room_name,
           r.description AS current_room_description
    FROM dbo.players AS p
    LEFT JOIN dbo.rooms AS r ON r.room_id = p.current_room_id
    WHERE p.player_id = @player_id;
END
GO

/* =====================================
   GetExits: exits from current room
===================================== */
CREATE OR ALTER PROCEDURE dbo.GetExits
    @player_id INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @room_id INT;

    SELECT @room_id = current_room_id
    FROM dbo.players
    WHERE player_id = @player_id;

    IF @room_id IS NULL
        THROW 50015, N'Player not found', 1;

    SELECT rc.direction,
           rc.is_locked,
           rc.to_room_id,
           r2.name AS to_room_name,
           it.name AS required_item_name
    FROM dbo.room_connections AS rc
    INNER JOIN dbo.rooms AS r2 ON r2.room_id = rc.to_room_id
    LEFT  JOIN dbo.items AS it ON it.item_id = rc.required_item_id
    WHERE rc.from_room_id = @room_id
    ORDER BY rc.direction;
END
GO

/* =====================================
   GetInventory
===================================== */
CREATE OR ALTER PROCEDURE dbo.GetInventory
    @player_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.players WHERE player_id = @player_id)
        THROW 50015, N'Player not found', 1;

    SELECT i.item_id,
           i.name,
           pi.quantity,
           i.is_consumable,
           i.heal_amount,
           i.energy_amount
    FROM dbo.player_items AS pi
    INNER JOIN dbo.items AS i ON i.item_id = pi.item_id
    WHERE pi.player_id = @player_id
    ORDER BY i.name;
END
GO

/* =====================================
   MovePlayer
   @direction can be 'n','north', etc.
   Throws:
     50010 - no exit that way
     50011 - locked
===================================== */
CREATE OR ALTER PROCEDURE dbo.MovePlayer
    @player_id INT,
    @direction NVARCHAR(16)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @dir NVARCHAR(16) = dbo.fn_normalize_direction(@direction);
    IF @dir IS NULL
        THROW 50010, N'Invalid direction', 1;

    DECLARE @cur INT, @to INT, @locked BIT;

    SELECT @cur = current_room_id
    FROM dbo.players
    WHERE player_id = @player_id;

    IF @cur IS NULL
        THROW 50015, N'Player not found', 1;

    SELECT TOP(1) @to = rc.to_room_id, @locked = rc.is_locked
    FROM dbo.room_connections AS rc
    WHERE rc.from_room_id = @cur
      AND LOWER(rc.direction) = @dir;

    IF @to IS NULL
        THROW 50010, N'No exit that way', 1;

    IF @locked = 1
        THROW 50011, N'Door is locked', 1;

    UPDATE dbo.players
    SET current_room_id = @to
    WHERE player_id = @player_id;

    DECLARE @to_name NVARCHAR(100) = (SELECT name FROM dbo.rooms WHERE room_id = @to);

    EXEC dbo.LogAction @player_id, N'move', CONCAT(N'to ', @to_name, N' (', @dir, N')');

    SELECT p.player_id,
           p.current_room_id,
           r.name AS current_room_name,
           p.health
    FROM dbo.players AS p
    INNER JOIN dbo.rooms AS r ON r.room_id = p.current_room_id
    WHERE p.player_id = @player_id;
END
GO

/* =====================================
   UnlockDoor
   Consumes required item if the item is consumable.
   Throws:
     50010 - no exit
     50012 - missing required item
===================================== */
CREATE OR ALTER PROCEDURE dbo.UnlockDoor
    @player_id INT,
    @direction NVARCHAR(16)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @dir NVARCHAR(16) = dbo.fn_normalize_direction(@direction);
    IF @dir IS NULL
        THROW 50010, N'Invalid direction', 1;

    DECLARE @cur INT;
    SELECT @cur = current_room_id
    FROM dbo.players
    WHERE player_id = @player_id;

    IF @cur IS NULL
        THROW 50015, N'Player not found', 1;

    DECLARE @conn_id INT, @locked BIT, @req_item INT;
    SELECT TOP(1)
        @conn_id = rc.connection_id,
        @locked  = rc.is_locked,
        @req_item = rc.required_item_id
    FROM dbo.room_connections AS rc
    WHERE rc.from_room_id = @cur
      AND LOWER(rc.direction) = @dir;

    IF @conn_id IS NULL
        THROW 50010, N'No exit that way', 1;

    IF @locked = 0
    BEGIN
        -- already unlocked
        SELECT CAST(0 AS INT) AS already_unlocked;
        RETURN;
    END

    IF @req_item IS NOT NULL
    BEGIN
        DECLARE @qty INT = (SELECT quantity FROM dbo.player_items WHERE player_id=@player_id AND item_id=@req_item);
        IF @qty IS NULL OR @qty <= 0
            THROW 50012, N'Missing required item', 1;

        -- consume if item is consumable
        IF (SELECT is_consumable FROM dbo.items WHERE item_id=@req_item) = 1
        BEGIN
            UPDATE dbo.player_items
            SET quantity = quantity - 1
            WHERE player_id=@player_id AND item_id=@req_item;

            DELETE FROM dbo.player_items
            WHERE player_id=@player_id AND item_id=@req_item AND quantity <= 0;
        END
    END

    UPDATE dbo.room_connections
    SET is_locked = 0
    WHERE connection_id = @conn_id;

    DECLARE @to_name NVARCHAR(100) = (
        SELECT r2.name FROM dbo.room_connections rc
        INNER JOIN dbo.rooms r2 ON r2.room_id = rc.to_room_id
        WHERE rc.connection_id = @conn_id
    );

    EXEC dbo.LogAction @player_id, N'unlock', CONCAT(N'opened to ', @to_name, N' (', @dir, N')');

    SELECT connection_id = @conn_id, is_locked = CAST(0 AS BIT);
END
GO

/* =====================================
   PickupItem
   Throws:
     50013 - no such item here
===================================== */
CREATE OR ALTER PROCEDURE dbo.PickupItem
    @player_id INT,
    @item_name NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @cur INT;
    SELECT @cur = current_room_id FROM dbo.players WHERE player_id = @player_id;
    IF @cur IS NULL
        THROW 50015, N'Player not found', 1;

    DECLARE @item_id INT = (SELECT item_id FROM dbo.items WHERE name = @item_name);
    IF @item_id IS NULL
        THROW 50013, N'No such item here', 1;

    DECLARE @room_qty INT = (
        SELECT quantity FROM dbo.room_items WHERE room_id=@cur AND item_id=@item_id
    );
    IF @room_qty IS NULL OR @room_qty <= 0
        THROW 50013, N'No such item here', 1;

    -- Move one unit from room to player's inventory
    UPDATE dbo.room_items
    SET quantity = quantity - 1
    WHERE room_id=@cur AND item_id=@item_id;

    DELETE FROM dbo.room_items
    WHERE room_id=@cur AND item_id=@item_id AND quantity <= 0;

    MERGE dbo.player_items AS tgt
    USING (SELECT @player_id AS player_id, @item_id AS item_id) AS src
    ON (tgt.player_id = src.player_id AND tgt.item_id = src.item_id)
    WHEN MATCHED THEN
        UPDATE SET quantity = tgt.quantity + 1
    WHEN NOT MATCHED THEN
        INSERT (player_id, item_id, quantity) VALUES (src.player_id, src.item_id, 1);

    EXEC dbo.LogAction @player_id, N'pickup', @item_name;

    SELECT i.item_id, i.name, pi.quantity
    FROM dbo.player_items AS pi
    INNER JOIN dbo.items AS i ON i.item_id = pi.item_id
    WHERE pi.player_id = @player_id AND pi.item_id = @item_id;
END
GO

/* =====================================
   UseItem
   Applies heal/energy and consumes if consumable.
   Throws:
     50014 - don't have that item
===================================== */
CREATE OR ALTER PROCEDURE dbo.UseItem
    @player_id INT,
    @item_name NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @item_id INT = (SELECT item_id FROM dbo.items WHERE name = @item_name);
    IF @item_id IS NULL
        THROW 50014, N'You do not have that item', 1;

    DECLARE @qty INT = (SELECT quantity FROM dbo.player_items WHERE player_id=@player_id AND item_id=@item_id);
    IF @qty IS NULL OR @qty <= 0
        THROW 50014, N'You do not have that item', 1;

    DECLARE @heal INT = (SELECT heal_amount FROM dbo.items WHERE item_id=@item_id);
    DECLARE @cons BIT = (SELECT is_consumable FROM dbo.items WHERE item_id=@item_id);

    -- Apply heal
    UPDATE dbo.players
    SET health = CASE WHEN @heal IS NULL THEN health ELSE health + @heal END
    WHERE player_id = @player_id;

    -- Consume
    IF @cons = 1
    BEGIN
        UPDATE dbo.player_items
        SET quantity = quantity - 1
        WHERE player_id=@player_id AND item_id=@item_id;

        DELETE FROM dbo.player_items
        WHERE player_id=@player_id AND item_id=@item_id AND quantity <= 0;
    END

    DECLARE @health INT = (SELECT health FROM dbo.players WHERE player_id=@player_id);

    EXEC dbo.LogAction @player_id, N'use', @item_name;

    SELECT @health AS health,
           (SELECT quantity FROM dbo.player_items WHERE player_id=@player_id AND item_id=@item_id) AS remaining_quantity;
END
GO

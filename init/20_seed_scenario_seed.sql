SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRAN;

    ------------------------------------------------------------
    -- Rooms
    ------------------------------------------------------------
    IF NOT EXISTS (SELECT 1 FROM dbo.rooms WHERE name=N'Starting Room')
        INSERT INTO dbo.rooms(name, description, is_locked) VALUES (N'Starting Room', N'Your starting point.', 0);

    IF NOT EXISTS (SELECT 1 FROM dbo.rooms WHERE name=N'Corridor')
        INSERT INTO dbo.rooms(name, description, is_locked) VALUES (N'Corridor', N'A narrow corridor.', 0);

    IF NOT EXISTS (SELECT 1 FROM dbo.rooms WHERE name=N'Storage')
        INSERT INTO dbo.rooms(name, description, is_locked) VALUES (N'Storage', N'A room full of supplies.', 0);

    IF NOT EXISTS (SELECT 1 FROM dbo.rooms WHERE name=N'Laboratory')
        INSERT INTO dbo.rooms(name, description, is_locked) VALUES (N'Laboratory', N'A lab with mysterious equipment.', 0);

    IF NOT EXISTS (SELECT 1 FROM dbo.rooms WHERE name=N'Guard Quarters')
        INSERT INTO dbo.rooms(name, description, is_locked) VALUES (N'Guard Quarters', N'The guards'' living space.', 1);

    IF NOT EXISTS (SELECT 1 FROM dbo.rooms WHERE name=N'Control Room')
        INSERT INTO dbo.rooms(name, description, is_locked) VALUES (N'Control Room', N'The heart of the facility.', 0);

    IF NOT EXISTS (SELECT 1 FROM dbo.rooms WHERE name=N'Airlock')
        INSERT INTO dbo.rooms(name, description, is_locked) VALUES (N'Airlock', N'The exit to freedom.', 0);

    ------------------------------------------------------------
    -- Capture IDs
    ------------------------------------------------------------
    DECLARE @rid_start INT = (SELECT TOP 1 room_id FROM dbo.rooms WHERE name=N'Starting Room');
    DECLARE @rid_corr  INT = (SELECT TOP 1 room_id FROM dbo.rooms WHERE name=N'Corridor');
    DECLARE @rid_store INT = (SELECT TOP 1 room_id FROM dbo.rooms WHERE name=N'Storage');
    DECLARE @rid_lab   INT = (SELECT TOP 1 room_id FROM dbo.rooms WHERE name=N'Laboratory');
    DECLARE @rid_guard INT = (SELECT TOP 1 room_id FROM dbo.rooms WHERE name=N'Guard Quarters');
    DECLARE @rid_ctrl  INT = (SELECT TOP 1 room_id FROM dbo.rooms WHERE name=N'Control Room');
    DECLARE @rid_air   INT = (SELECT TOP 1 room_id FROM dbo.rooms WHERE name=N'Airlock');

    ------------------------------------------------------------
    -- Connections
    ------------------------------------------------------------
    -- Starting Room → Corridor
    IF NOT EXISTS (SELECT 1 FROM dbo.room_connections WHERE from_room_id=@rid_start AND to_room_id=@rid_corr)
        INSERT INTO dbo.room_connections(from_room_id,to_room_id,direction,is_locked) VALUES (@rid_start,@rid_corr,'east',0);

    -- Corridor → Storage
    IF NOT EXISTS (SELECT 1 FROM dbo.room_connections WHERE from_room_id=@rid_corr AND to_room_id=@rid_store)
        INSERT INTO dbo.room_connections(from_room_id,to_room_id,direction,is_locked) VALUES (@rid_corr,@rid_store,'south',0);

    -- Corridor → Laboratory (locked, Adrenaline Shot required)
    DECLARE @itm_adrenaline INT = (SELECT TOP 1 item_id FROM dbo.items WHERE name=N'Adrenaline Shot');
    IF NOT EXISTS (SELECT 1 FROM dbo.room_connections WHERE from_room_id=@rid_corr AND to_room_id=@rid_lab)
        INSERT INTO dbo.room_connections(from_room_id,to_room_id,direction,is_locked,required_item_id)
        VALUES (@rid_corr,@rid_lab,'east',1,@itm_adrenaline);

    -- Storage → Guard Quarters (locked, Bandage required)
    DECLARE @itm_bandage INT = (SELECT TOP 1 item_id FROM dbo.items WHERE name=N'Bandage');
    IF NOT EXISTS (SELECT 1 FROM dbo.room_connections WHERE from_room_id=@rid_store AND to_room_id=@rid_guard)
        INSERT INTO dbo.room_connections(from_room_id,to_room_id,direction,is_locked,required_item_id)
        VALUES (@rid_store,@rid_guard,'east',1,@itm_bandage);

    -- Laboratory → Control Room
    IF NOT EXISTS (SELECT 1 FROM dbo.room_connections WHERE from_room_id=@rid_lab AND to_room_id=@rid_ctrl)
        INSERT INTO dbo.room_connections(from_room_id,to_room_id,direction,is_locked) VALUES (@rid_lab,@rid_ctrl,'north',0);

    -- Guard Quarters → Control Room
    IF NOT EXISTS (SELECT 1 FROM dbo.room_connections WHERE from_room_id=@rid_guard AND to_room_id=@rid_ctrl)
        INSERT INTO dbo.room_connections(from_room_id,to_room_id,direction,is_locked) VALUES (@rid_guard,@rid_ctrl,'north',0);

    -- Control Room → Airlock
    IF NOT EXISTS (SELECT 1 FROM dbo.room_connections WHERE from_room_id=@rid_ctrl AND to_room_id=@rid_air)
        INSERT INTO dbo.room_connections(from_room_id,to_room_id,direction,is_locked) VALUES (@rid_ctrl,@rid_air,'east',0);

    ------------------------------------------------------------
    -- Room Items
    ------------------------------------------------------------
    DECLARE @itm_potion INT = (SELECT TOP 1 item_id FROM dbo.items WHERE name=N'Healing Potion');
    DECLARE @itm_energy INT = (SELECT TOP 1 item_id FROM dbo.items WHERE name=N'Energy Bar');

    -- Storage: potion + energy
    IF @itm_potion IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.room_items WHERE room_id=@rid_store AND item_id=@itm_potion)
        INSERT INTO dbo.room_items(room_id,item_id) VALUES (@rid_store,@itm_potion);
    IF @itm_energy IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.room_items WHERE room_id=@rid_store AND item_id=@itm_energy)
        INSERT INTO dbo.room_items(room_id,item_id) VALUES (@rid_store,@itm_energy);

    -- Laboratory: adrenaline
    IF @itm_adrenaline IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.room_items WHERE room_id=@rid_lab AND item_id=@itm_adrenaline)
        INSERT INTO dbo.room_items(room_id,item_id) VALUES (@rid_lab,@itm_adrenaline);

    -- Guard Quarters: bandage
    IF @itm_bandage IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.room_items WHERE room_id=@rid_guard AND item_id=@itm_bandage)
        INSERT INTO dbo.room_items(room_id,item_id) VALUES (@rid_guard,@itm_bandage);

    -- Control Room: extra energy bar
    IF @itm_energy IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.room_items WHERE room_id=@rid_ctrl AND item_id=@itm_energy)
        INSERT INTO dbo.room_items(room_id,item_id) VALUES (@rid_ctrl,@itm_energy);

    -- (Optional Patch) Corridor → Laboratory 문 기본 해제
    UPDATE rc
    SET is_locked = 0, required_item_id = NULL
    FROM dbo.room_connections rc
    JOIN dbo.rooms r1 ON r1.room_id = rc.from_room_id AND r1.name = N'Corridor'
    JOIN dbo.rooms r2 ON r2.room_id = rc.to_room_id   AND r2.name = N'Laboratory';

    COMMIT;
    PRINT N'[scenario seed] Applied successfully.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    DECLARE @msg NVARCHAR(4000)=ERROR_MESSAGE();
    RAISERROR('[scenario seed] Failed: %s',16,1,@msg);
END CATCH;


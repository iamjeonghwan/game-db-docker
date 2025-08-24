
/*
  05_seed_items.sql
  Base item master rows needed by scenario/world seeds.
  Idempotent inserts keyed by UNIQUE name.
*/

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRAN;

    -- Healing Potion: consumable, medium heal
    IF NOT EXISTS (SELECT 1 FROM dbo.items WHERE name = N'Healing Potion')
    BEGIN
        INSERT INTO dbo.items(name, description, is_consumable, heal_amount, energy_amount)
        VALUES (N'Healing Potion', N'Restores a fair amount of health.', 1, 30, 0);
    END

    -- Energy Bar: consumable, small heal/energy
    IF NOT EXISTS (SELECT 1 FROM dbo.items WHERE name = N'Energy Bar')
    BEGIN
        INSERT INTO dbo.items(name, description, is_consumable, heal_amount, energy_amount)
        VALUES (N'Energy Bar', N'A quick bite that offers a small boost.', 1, 10, 10);
    END

    -- Adrenaline Shot: treat as a key for doors (NOT consumed on unlock)
    IF NOT EXISTS (SELECT 1 FROM dbo.items WHERE name = N'Adrenaline Shot')
    BEGIN
        INSERT INTO dbo.items(name, description, is_consumable, heal_amount, energy_amount)
        VALUES (N'Adrenaline Shot', N'Used to bypass security in certain areas.', 0, 0, 0);
    END

    -- Bandage: treat as a key for doors (NOT consumed on unlock)
    IF NOT EXISTS (SELECT 1 FROM dbo.items WHERE name = N'Bandage')
    BEGIN
        INSERT INTO dbo.items(name, description, is_consumable, heal_amount, energy_amount)
        VALUES (N'Bandage', N'A required item for access to some rooms.', 0, 0, 0);
    END

    COMMIT;
    PRINT N'[items seed] Upserted base items successfully.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    THROW;
END CATCH;

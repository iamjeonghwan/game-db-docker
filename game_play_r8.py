import os
import sys
import pyodbc
from typing import List, Tuple, Optional, Dict

# -----------------------------
# Configuration
# -----------------------------
DRIVER = "ODBC Driver 17 for SQL Server"
SERVER = "localhost\\SQLEXPRESS"  # Change if needed
DATABASE = "game_demo"

CONN_STR = f"DRIVER={{{DRIVER}}};SERVER={SERVER};DATABASE={DATABASE};Trusted_Connection=yes"


# -----------------------------
# DB helpers
# -----------------------------
def connect_db():
    try:
        conn = pyodbc.connect(CONN_STR, autocommit=False)
        return conn
    except Exception as e:
        print("❌ Failed to connect to database.")
        print(str(e))
        sys.exit(1)


def login(username: str):
    """Get (or create) the player and return (conn, player_id)."""
    conn = connect_db()
    cursor = conn.cursor()
    try:
        row = cursor.execute("EXEC dbo.LoginOrRegister ?", username).fetchone()
        if row and row[0]:
            conn.commit()
            return conn, row[0]
    except Exception:
        conn.rollback()

    # Fallback #1: try to find an existing player
    row = cursor.execute("SELECT player_id FROM dbo.players WHERE username = ?", username).fetchone()
    if row:
        conn.commit()
        return conn, row[0]

    # Fallback #2: safe insert with current_room_id defaulting to 1
    row = cursor.execute(
        "INSERT INTO dbo.players (username, current_room_id) OUTPUT INSERTED.player_id VALUES (?, 1)",
        username
    ).fetchone()
    conn.commit()
    return conn, row[0]


def get_status(cursor, player_id: int) -> Optional[Tuple[int, str, int]]:
    """Return (room_id, room_name, health) for player, or None if not found."""
    row = cursor.execute(
        """
        SELECT p.current_room_id, r.name, p.health
        FROM dbo.players AS p
        LEFT JOIN dbo.rooms AS r ON r.room_id = p.current_room_id
        WHERE p.player_id = ?
        """,
        player_id
    ).fetchone()
    if not row:
        return None
    return row[0], (row[1] or f"Room {row[0]}"), row[2]


def get_exits(cursor, room_id: int) -> List[Tuple[str, str]]:
    """Return list of (direction, to_room_name) from a room."""
    rows = cursor.execute(
        """
        SELECT rc.direction, ISNULL(r2.name, CONCAT('Room ', rc.to_room_id)) AS to_name
        FROM dbo.room_connections rc
        LEFT JOIN dbo.rooms r2 ON r2.room_id = rc.to_room_id
        WHERE rc.from_room_id = ?
        ORDER BY rc.direction
        """,
        room_id
    ).fetchall()
    return [(r[0], r[1]) for r in rows]


def exits_str(cursor, room_id: int) -> str:
    ex = get_exits(cursor, room_id)
    return ", ".join([f"{d}→{n}" for d, n in ex]) if ex else "(none)"


def print_status(cursor, player_id: int):
    status = get_status(cursor, player_id)
    if not status:
        print("⚠️ Cannot retrieve player status.")
        return
    room_id, room_name, health = status
    print(f"📍 Room: {room_name} (ID {room_id}) | ❤️ Health: {health} | ➡️ Exits: {exits_str(cursor, room_id)}")


def show_inventory(cursor, player_id: int):
    try:
        rows = cursor.execute("EXEC dbo.GetInventory ?", player_id).fetchall()
        if rows:
            print("🎒 Inventory:")
            for item_name, qty in rows:
                print(f"- {item_name} x{qty}")
        else:
            print("🗑️ Inventory is empty.")
    except Exception:
        print("❌ Failed to fetch inventory.")


def show_recent_log(cursor, player_id: int, limit: int = 10):
    """Display last N actions from action_log."""
    try:
        rows = cursor.execute(
            """
            SELECT TOP (?)
                   CONVERT(varchar(19), action_time, 120) AS ts,
                   action,
                   details
            FROM dbo.action_log
            WHERE player_id = ?
            ORDER BY action_time DESC
            """,
            limit, player_id
        ).fetchall()
        if not rows:
            print("📭 No recent actions.")
            return
        print(f"🧾 Recent actions (last {limit}):")
        for ts, action, details in rows:
            details = details or ""
            print(f"- [{ts}] {action}: {details}")
    except Exception:
        print("❌ Failed to fetch recent actions.")


# -----------------------------
# Movement argument resolver
# -----------------------------
def resolve_move_argument(cursor, player_id: int, arg: str) -> Optional[str]:
    """
    Accept either a direction ('east') or a room name/partial ('Crew Quarters').
    Return a direction to move, or None if ambiguous/not found.
    """
    arg_norm = arg.strip().lower()
    room_id, _, _ = get_status(cursor, player_id)
    exits = get_exits(cursor, room_id)  # list of (dir, to_name)
    dirs = {d.lower(): d for d, _ in exits}

    # Case 1: it's already a direction
    if arg_norm in dirs:
        return dirs[arg_norm]

    # Case 2: try to resolve by room name (exact, then partial)
    matches = [(d, name) for d, name in exits if name.lower() == arg_norm]
    if not matches:
        matches = [(d, name) for d, name in exits if arg_norm in name.lower()]

    if len(matches) == 1:
        return matches[0][0]  # direction
    elif len(matches) > 1:
        print("⚠️ Ambiguous destination. Please specify a direction among:")
        for d, name in matches:
            print(f"  - {d} → {name}")
        return None
    else:
        return None


# -----------------------------
# Game Loop
# -----------------------------
HELP_TEXT = (
    "📘 Available commands:\n"
    "  move <dir|room>   - Move by direction (e.g., east) or destination name (e.g., Crew Quarters)\n"
    "  unlock <dir>      - Unlock the door in a direction (consumes required item)\n"
    "  pickup <item>     - Pick up an item in this room (exact item name)\n"
    "  use <item>        - Use an item from your inventory\n"
    "  inventory | items - Show your inventory with counts\n"
    "  log [n]           - Show last n actions (default 10)\n"
    "  help              - Show this help\n"
    "  exit              - Quit the game"
)


def game_loop(conn, player_id: int):
    cursor = conn.cursor()
    print(HELP_TEXT)
    print_status(cursor, player_id)

    while True:
        cmd = input("\n> ").strip()
        if not cmd:
            continue
        low = cmd.lower()

        if low in ("exit", "quit"):
            print("👋 Goodbye!")
            break

        elif low == "help":
            print(HELP_TEXT)
            print_status(cursor, player_id)

        elif low in ("items", "inventory"):
            show_inventory(cursor, player_id)
            print_status(cursor, player_id)

        elif low.startswith("log"):
            parts = low.split()
            n = 10
            if len(parts) >= 2 and parts[1].isdigit():
                n = max(1, min(100, int(parts[1])))
            show_recent_log(cursor, player_id, n)

        elif low.startswith("unlock "):
            direction = cmd.split(maxsplit=1)[1]  # keep original case for message
            try:
                room_id, _, _ = get_status(cursor, player_id)
                cursor.execute("EXEC dbo.UnlockDoor ?, ?, ?", player_id, room_id, direction)
                conn.commit()
                print(f"🔓 Unlocked the door to the {direction}.")
            except pyodbc.Error as e:
                m = str(e)
                if "50011" in m:
                    print("ℹ️ That door doesn't require an item.")
                elif "50012" in m:
                    print("🚫 You don't have the required item.")
                elif "50010" in m:
                    print("❌ No such door from here.")
                elif "50004" in m:
                    print("💪 You're too weak to force this door.")
                else:
                    print("❌ Failed to unlock.")
            print_status(cursor, player_id)

        elif low.startswith("move "):
            arg = cmd.split(maxsplit=1)[1]
            direction = resolve_move_argument(cursor, player_id, arg)
            if not direction:
                print("🚦 Tip: try 'move east' or 'move south'.")
                print_status(cursor, player_id)
                continue
            try:
                cursor.execute("EXEC dbo.MovePlayer ?, ?", player_id, direction)
                conn.commit()
                # After moving, print status and check for victory
                print_status(cursor, player_id)
                status = get_status(cursor, player_id)
                if status:
                    _, room_name, health = status
                    if health <= 0:
                        print("💀 You have died. Game Over.")
                        break
                    if "airlock" in room_name.lower():
                        print("🏁 You reached the Airlock and escaped. Congratulations! 🎉")
                        break
            except pyodbc.Error as e:
                msg = str(e)
                if "No connected room in that direction" in msg or "50003" in msg:
                    print("🚫 No connected room that way.")
                    print_status(cursor, player_id)
                    continue
                if "Cannot move in that direction" in msg or "50001" in msg:
                    print("🚫 You cannot go that way.")
                    print_status(cursor, player_id)
                    continue
                elif "You are too weak to open the locked door" in msg or "50004" in msg:
                    print("💪 You are too weak to open that locked door.")
                    print_status(cursor, player_id)
                    continue
                elif "You are unconscious and cannot move" in msg or "50002" in msg:
                    print("💤 You are unconscious and cannot move. Try restoring your health.")
                    print_status(cursor, player_id)
                    continue
                else:
                    print("❌ Unexpected error during movement.")
                    raise

        elif low.startswith("pickup "):
            item_name = cmd.split(maxsplit=1)[1]
            room_id, _, _ = get_status(cursor, player_id)
            try:
                cursor.execute("EXEC dbo.PickupItem ?, ?, ?", player_id, room_id, item_name)
                conn.commit()
                print(f"👜 Picked up: {item_name}")
            except pyodbc.Error as e:
                msg = str(e)
                if "Item not found" in msg or "50030" in msg:
                    print("❓ Unknown item name.")
                elif "Item not available in this room" in msg or "50031" in msg:
                    print("🪫 That item is not available in this room.")
                else:
                    print("❌ Failed to pick up item.")
                continue
            print_status(cursor, player_id)

        elif low.startswith("use "):
            item_name = cmd.split(maxsplit=1)[1]
            try:
                cursor.execute("EXEC dbo.UseItem ?, ?", player_id, item_name)
                conn.commit()
                print(f"✨ Used: {item_name}")
            except pyodbc.Error as e:
                msg = str(e)
                if "Item cannot be used" in msg or "50020" in msg:
                    print("⚠️ This item can't be used.")
                elif "You do not have this item" in msg or "50021" in msg:
                    print("🚫 You don’t have that item.")
                else:
                    print("❌ Failed to use item.")
            print_status(cursor, player_id)

        else:
            print("❓ Unknown command. Type 'help' to see available commands.")


# -----------------------------
# Main
# -----------------------------
def main():
    print("=== Text Dungeon ===")
    username = input("Enter your username: ").strip()
    if not username:
        print("Username is required.")
        sys.exit(1)

    conn = None
    try:
        conn, player_id = login(username)
        print(f"👤 Logged in as '{username}' (ID: {player_id})")
        game_loop(conn, player_id)

    except Exception as e:
        print("❌ A fatal error occurred.")
        print(str(e))
        sys.exit(2)

    finally:
        try:
            if conn:
                conn.close()
        except Exception:
            pass


if __name__ == "__main__":
    main()

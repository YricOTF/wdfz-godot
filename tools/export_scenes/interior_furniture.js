// Furniture plans use tile centres for interaction and metre-sized models for collision.
window.NativeFurniture = (() => {
  function place(room, draw, kind, col, row, turn = 0, tile = 'o') {
    const x = Math.round(col), y = Math.round(row), key = [x,y];
    const current = room.grid[y]?.[x];
    room.furniture ??= {};
    if ((current !== '.' && current !== tile) || room.furniture[key]) {
      throw new Error(`Furniture overlaps ${room.id} at ${key} (${kind} / ${current})`);
    }
    room.grid[y][x] = tile;
    room.furniture[key] = {draw, kind, col, row, turn};
  }

  function clear(room, tiles) {
    for (const row of room.grid) {
      for (let x = 0; x < row.length; x++) if (tiles.includes(row[x])) row[x] = '.';
    }
  }

  function render(c, x, y) {
    const item = c.R.furniture?.[[x,y]];
    if (!item) return false;
    const {draw, kind, col, row, turn} = item;
    const K = c.K, cx = c.CX(col), cz = c.CZ(row);
    const angle = turn * Math.PI / 2;
    const cs = Math.round(Math.cos(angle)), sn = Math.round(Math.sin(angle));
    function solid(px, pz, width, depth, top, bottom = 0) {
      const x = cx + cs*px + sn*pz, z = cz - sn*px + cs*pz;
      const hw = (cs ? width : depth)/2, hd = (cs ? depth : width)/2;
      c.R.propExtra.push({x0:x-hw, x1:x+hw, z0:z-hd, z1:z+hd, y0:bottom, y1:top});
    }
    K.frame(cx, cz, angle);
    draw(kind, K, solid, x, y);
    K.unframe();
    return true;
  }

  return {place, clear, render};
})();

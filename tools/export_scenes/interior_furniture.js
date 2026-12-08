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

  function site(room, col, row, spec) {
    const item = room.furniture[[Math.round(col), Math.round(row)]];
    if (!item || item.site) throw new Error(`Invalid loot site ${room.id}:${spec.id} at ${col},${row}`);
    item.site = spec;
  }

  function render(c, x, y) {
    const item = c.R.furniture?.[[x,y]];
    if (!item) return false;
    const {draw, kind, col, row, turn} = item;
    const K = c.K, cx = c.CX(col), cz = c.CZ(row);
    const angle = turn * Math.PI / 2;
    const cs = Math.round(Math.cos(angle)), sn = Math.round(Math.sin(angle));
    const metres = (a, h, b) => [cx+cs*a+sn*b, h, cz-sn*a+cs*b].map(v => +v.toFixed(4));
    const spec = item.site;
    const loot = spec && {...spec, id:`${c.R.id}:${spec.id}`, cell:[x,y], parts:[]};
    if (loot) {
      for (const field of ['point','handle','stand','sign']) {
        if (loot[field]) loot[field] = metres(...loot[field]);
      }
      c.lootSites ??= [];
      c.lootSites.push(loot);
      c.R.lootSites = c.lootSites;
      if (loot.sign) loot.yaw = angle;
    }
    function solid(px, pz, width, depth, top, bottom = 0) {
      const x = cx + cs*px + sn*pz, z = cz - sn*px + cs*pz;
      const hw = (cs ? width : depth)/2, hd = (cs ? depth : width)/2;
      c.R.propExtra.push({x0:x-hw, x1:x+hw, z0:z-hd, z1:z+hd, y0:bottom, y1:top});
    }
    // Keep each moving part in a named node with its origin on the hinge or rail.
    // The same transform also places its closed collision box and animation axis.
    function part(suffix, pivotX, pivotZ, bounds, motion, build) {
      if (!loot) { build(K); return; }
      const t = K.T;
      const yaw = Math.atan2(t.s, t.c);
      const pivot = [t.x+t.c*pivotX+t.s*pivotZ, 0, t.z-t.s*pivotX+t.c*pivotZ];
      const name = loot.id.replaceAll(':','_')+'_'+suffix;
      loot.parts.push({name, pivot:pivot.map(v => +v.toFixed(4)), yaw, bounds, ...motion});
      if (!c.meshes) return;
      const leafKit = new window.Kit();
      leafKit.frame(-pivotX,-pivotZ,0);
      const insert = build(leafKit);
      const leaf = leafKit.build();
      if (insert) leaf.add(insert);
      leaf.position.set(...pivot);
      leaf.rotation.y = yaw;
      leaf.name = name;
      leaf.userData = {loot_part:name};
      c.meshes.push(leaf);
    }
    K.frame(cx, cz, angle);
    draw(kind, K, solid, x, y, spec, part);
    K.unframe();
    return true;
  }

  return {place, clear, site, render};
})();

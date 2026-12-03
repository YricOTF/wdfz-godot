// Each office opens onto the south corridor. Coordinates are floor tiles,
// with x measured from the first clear column of the office.
window.NativeOffices = (() => {
  function staffOffice(middleDesk) {
    return [['desk', 2, 3], [middleDesk, 5, 6, 1], ['desk', 2, 9, 3], ['files', 1, 1], ['cabinet', 5, 1], ['bench', 5, 13, 3]];
  }
  const plans = {
    clinic: [['desk', 2, 5, 1], ['cabinet', 1, 2], ['bench', 3, 10, 1]],
    reception: [['desk', 2, 4], ['files', 5, 2], ['desk', 5, 8, 1], ['bench', 1, 12, 1]],
    staff: staffOffice('computer'),
    paperwork: staffOffice('filing'),
    records: [['files', 2, 2], ['files', 5, 2], ['files', 1, 6, 1], ['files', 1, 9, 1], ['desk', 4, 10, 2], ['cabinet', 5, 13]],
    meeting: [['meeting', 3, 6], ['files', 5, 2], ['desk', 1, 12, 3], ['cabinet', 5, 11]],
    principal: [['desk', 3, 5, 2], ['cabinet', 5, 2], ['files', 1, 2], ['meeting', 4, 10], ['bench', 1, 13, 1]],
    registry: [['desk', 4, 3], ['files', 1, 6, 1], ['cabinet', 6, 2], ['desk', 4, 9, 2], ['bench', 1, 12, 1]],
  };
  const floors = [
    ['clinic', 'reception', 'records', 'paperwork', 'meeting', 'registry'],
    [null, 'meeting', 'staff', 'records', 'reception', 'paperwork'],
    ['records', 'paperwork', 'meeting', 'registry', 'staff', 'reception'],
    ['staff', 'meeting', 'reception', 'paperwork', 'registry', 'records'],
    ['principal', 'reception', 'meeting', 'records', 'staff', 'meeting'],
  ];
  const columns = [1, 10, 18, 26, 34, 42];
  const tiles = {desk:'d', lending:'d', computer:'d', filing:'d', files:'R', cabinet:'f', meeting:'o', bench:'o'};
  function arrange(rooms) {
    for (let f = 1; f <= floors.length; f++) {
      const room = rooms['admin' + f];
      room.officeFurniture = {};
      for (const row of room.grid) {
        for (let col = 0; col < row.length; col++) if (row[col] === 'd') row[col] = '.';
      }
      function place(kind, x, y, turn = 0) {
        if (!['.', 'f'].includes(room.grid[y][x])) throw new Error('Office furniture overlaps ' + room.id + ' ' + [x,y]);
        room.grid[y][x] = tiles[kind];
        room.officeFurniture[[x,y]] = [kind, turn];
      }
      floors[f-1].forEach((plan, index) => {
        if (!plan) return; // The broadcast studio has equipment and doors of its own.
        for (const [kind, dx, y, turn] of plans[plan]) place(kind, columns[index] + dx, y, turn);
      });
      // The displayed archive notice is attached to this cabinet in the academic office.
      if (f === 1) place('cabinet', 46, 2);
      // The lending card is read from the east-wall desk in the third-floor archive.
      if (f === 3) place('lending', 8, 2, 3);
    }
  }

  function render(c, x, y) {
    const item = c.R.officeFurniture?.[[x,y]];
    if (!item) return false;
    const [kind, turn] = item;
    const K = c.K, cx = c.CX(x), cz = c.CZ(y);
    const angle = turn * Math.PI / 2, cs = Math.round(Math.cos(angle)), sn = Math.round(Math.sin(angle));
    K.frame(cx, cz, angle);
    function solid(x, z, w, d, top, bottom = 0) {
      const px = cx + cs*x + sn*z, pz = cz - sn*x + cs*z;
      const hw = (cs ? w : d)/2, hd = (cs ? d : w)/2;
      c.R.propExtra.push({kind:'office', x0:px-hw, x1:px+hw, z0:pz-hd, z1:pz+hd, y0:bottom, y1:top});
    }
    function chair(x, z, turn = 0) {
      K.asset('chair_office', x, 0, z, turn);
      solid(x, z, .54, .52, .51);
      solid(x + .235*Math.sin(turn), z + .235*Math.cos(turn), .45, .09, 1.11, .51);
    }
    function papers(x, y, z) {
      K.box('paper', x, y+.013, z, .34, .026, .24, 0x395863, 1);
      K.box('paper', x+.015, y+.035, z+.016, .29, .016, .21, 0xe8dfcd, 1);
      K.box('metal', x+.11, y+.046, z-.035, .03, .006, .055, 0x72736a, 1);
    }
    function table(width, depth) {
      K.box('wood', 0, .748, 0, width, .052, depth, 0xb69a74, 1);
      for (const s of [-1,1]) K.box('wood', s*(width/2-.12), .36, 0, .052, .72, depth-.13, 0x705b48, 1);
      solid(0, 0, width, depth, .774);
    }
    switch (kind) {
      case 'computer':
        K.asset('desk_office', 0, 0, 0, 0);
        solid(0, 0, 1.15, .86, .75);
        solid(-.07, -.16, .46, .13, 1.21, .75);
        chair(0, .72);
        break;
      case 'lending':
      case 'filing':
      case 'desk':
        table(1.55, .78);
        K.box('wood', -.46, .41, 0, .42, .60, .64, 0x8d745b, 1);
        for (let j=0; j<3; j++) {
          K.box('wood', -.46, .21+.19*j, .33, .39, .17, .025, 0xa58b6c, 1);
          K.box('metal', -.46, .24+.19*j, .352, .14, .014, .023, 0x454f4e, 1);
        }
        if (kind === 'filing') {
          // A tied archive folder and an open register on the searchable work surface.
          K.box('paper', -.44, .806, -.10, .36, .064, .28, 0xb79262, 1);
          K.box('fabric', -.44, .839, -.10, .014, .004, .28, 0xede2c8, 1);
          K.box('paper', .16, .786, .08, .50, .024, .32, 0x53695a, 1);
          for (const x of [.04, .28]) K.box('paper', x, .805, .08, .23, .014, .30, 0xe9e0c9, 1);
        } else {
          if (kind === 'lending') K.box('paper', 0, .791, 0, .34, .034, .25, 0x496760, 1);
          else papers(.15,.774,.10);
          K.box('plastic', -.45,.825,-.15,.27,.10,.18,0x344747,1);
          K.box('plastic', -.45,.878,-.15,.29,.036,.066,0x283431,1);
        }
        chair(.10, .72);
        break;
      case 'cabinet':
        K.asset('cabinet_tall', 0, 0, 0, 0);
        solid(0,0,.70,.57,1.70);
        break;
      case 'files':
        // Open shelves with upright labelled binders and a locking lower cupboard.
        K.box('wood',0,.87,-.20,1.16,1.74,.045,0x83735d,1);
        for (const s of [-1,1]) K.box('wood',s*.563,.87,0,.034,1.74,.43,0xb09977,1);
        for (const h of [.04,.61,1.13,1.72]) K.box('wood',0,h,0,1.16,.038,.43,0xb09977,1);
        for (const s of [-1,1]) {
          K.box('wood',s*.277,.31,.19,.535,.55,.04,0x978267,1);
          K.box('metal',s*.09,.43,.219,.076,.018,.022,0x484e49,1);
        }
        for (const h of [.633,1.153]) {
          for (let j=0;j<8;j++) {
            const bx=-.46+j*.110, bh=.315+.035*((j+x+y)%3);
            const tint=[0x46665f,0x596a80,0x9a775f,0xc4b38d][(j+x+y)%4];
            K.box('paper',bx,h+bh/2,-.015,.084,bh,.32,tint,1);
            K.box('paper',bx,h+.17,.148,.056,.085,.006,0xded8c9,1);
          }
        }
        solid(0,0,1.16,.44,1.74);
        break;
      case 'meeting':
        table(2.75,1.05);
        papers(-.74,.774,.16);
        papers(.34,.774,-.13);
        for (const ex of [-.85,0,.85]) {
          chair(ex,.90);
          chair(ex,-.90,Math.PI);
        }
        break;
      case 'bench':
        for (const ex of [-.50,0,.50]) {
          K.box('fabric',ex,.46,0,.47,.09,.49,0x5c7574,1);
          K.box('fabric',ex,.72,.205,.47,.45,.063,0x647f7b,1);
        }
        K.box('metal',0,.37,0,1.51,.06,.07,0x596464,1);
        for (const ex of [-.55,.55]) {
          K.box('metal',ex,.18,0,.048,.36,.09,0x727c78,1);
          K.box('metal',ex,.025,0,.07,.05,.44,0x596464,1);
        }
        solid(0,0,1.48,.49,.505);
        solid(0,.205,1.48,.065,.945,.505);
        break;
    }
    K.unframe();
    return true;
  }
  return {arrange, render};
})();

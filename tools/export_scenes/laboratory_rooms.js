// Clear spans of the five original laboratory bays. Doors remain on the south wall.
window.NativeLabs = (() => {
  const bays = [[1,9], [11,18], [20,27], [29,36], [38,48]];
  const top = 0x373e40, enamel = 0xbec5bb, rail = 0x507275, steel = 0x8b989c;
  const benchWidth = 2.30, benchDepth = .86;
  const tiles = {dry:'q', wet:'l', demonstration:'K', wetDemo:'K', musicDesk:'K', map:'x', piano:'p', studentPC:'n'};

  function plan(room) {
    function add(kind, col, row, turn = 0) {
      window.NativeFurniture.place(room, draw, kind, col, row, turn, tiles[kind] || 'o');
    }
    function teachingBay(bay, kind, positions = [4.1,6.65,9.2,11.75], readingGap = -1) {
      const [left, right] = bays[bay];
      for (const row of positions) {
        if (row !== readingGap) add(kind, left+1.60, row);
        add(kind, left+5.65, row);
      }
      add('board', right+.38, 2.1, -1);
      add('cabinet', left+1.65, 13.98, 2);
    }
    switch (room.id) {
      case 'lab1':
        // Leave the wall exhibit's full approach in the western physics room.
        teachingBay(0, 'dry', [4.1,6.65,9.2,11.75], 9.2);
        add('worktop', 4.65, 1.36);
        teachingBay(1, 'dry', [4.55,7.15,9.75,12.15]);
        // Keep the approach in front of the main apparatus clear for its animations.
        add('demonstration', 25, 1);
        add('dry', 21.65, 5.2);
        add('dry', 21.65, 8.8);
        add('cabinet', 21.85, 13.95, 2);
        add('cabinet', 26.5, 13.95, 2);
        teachingBay(3, 'dry');
        add('worktop', 32.6, 1.4);
        add('worktop', 41.8, 4.2);
        add('worktop', 43.4, 8.55, 1);
        add('cabinet', 47.87, 5.1, -1);
        add('cabinet', 47.87, 7, -1);
        add('cabinet', 46, 13.95, 2);
        break;
      case 'lab2':
        teachingBay(0, 'wet', [4.2,6.8,9.4,11.9]);
        add('wash', 1.07, 12.9, 1);
        add('worktop', 4.65, 1.36);
        teachingBay(1, 'wet', [4.55,7.15,9.91,12.15]);
        add('worktop', 12.68, 1.38);
        add('wetDemo', 25, 1);
        teachingBay(2, 'wet');
        teachingBay(3, 'wet');
        add('worktop', 32.65, 1.36);
        add('wash', 35.05, 13.97, 2);
        // Wet preparation and equipment storage occupy the wider eastern room.
        add('hood', 46.3, 13.96, 2);
        add('wash', 47.94, 5.2, -1);
        add('cabinet', 47.95, 8.1, -1);
        add('cabinet', 38.08, 5.3, 1);
        add('cabinet', 38.08, 7.28, 1);
        add('wet', 42.45, 5.05);
        add('worktop', 43.7, 9.9, 1);
        break;
      case 'lab3':
        // Paired computer stations, cross aisles and room to stand behind each row.
        // The first row leaves a larger open area beside the teaching station.
        for (const col of [3,4, 14,15, 19,20, 24,25, 29,30]) add('studentPC', col, 4);
        for (const row of [6,9,12]) {
          for (const col of [3,4, 8,9, 13,14, 19,20, 24,25, 29,30]) add('studentPC', col, row);
        }
        add('cabinet', 1.08, 5.5, 1);
        add('cabinet', 1.08, 7.5, 1);
        add('cabinet', 32.92, 10.95, -1);
        // Leave the locked network-centre door and its live consoles in place.
        add('worktop', 47.83, 9.3, -1);
        break;
      case 'lab4':
        // Geography has room-scale exhibits and a work area instead of rows of map stands.
        add('map', 2.55, 3.4, 1);
        add('map', 8.15, 7.6, -1);
        add('study', 4.3, 6.4);
        add('study', 4.3, 10.4);
        add('cabinet', 2.4, 13.98, 2);
        add('map', 17.75, 5, -1);
        add('study', 13.15, 5.6, 1);
        add('study', 15.38, 10.5);
        add('cabinet', 17.2, 13.95, 2);
        add('demonstration', 25, 1);
        add('map', 26.8, 6.3, -1);
        add('study', 22.3, 7.1);
        add('study', 24.7, 11.3);
        add('cabinet', 21.3, 13.98, 2);
        // Biology and preparation are set up for small groups and shared instruments.
        teachingBay(3, 'wet', [4.6,7.65,10.7]);
        add('worktop', 32.55, 1.4);
        add('wash', 47.92, 6.3, -1);
        add('cabinet', 47.98, 9.8, -1);
        add('cabinet', 47.98, 11.78, -1);
        add('study', 42, 5.5);
        add('study', 43.5, 9.15);
        break;
      case 'lab5':
        // Keep each piano interaction and the two teaching rooms' usable seats.
        for (const col of [5,14,23,32,41]) add('piano', col, 1);
        add('musicDesk', 25, 1);
        add('cabinet', 2.25, 13.95, 2);
        add('cabinet', 17.55, 13.95, 2);
        for (const [col, row, facing] of [[21.5,5.3,1],[26.4,5.3,-1],[22.5,8.1,0],[25.5,8.1,0]]) {
          add('musicStand', col, row, facing);
        }
        add('musicStand', 31.8, 5.5, 1);
        add('musicStand', 34.2, 8.3, -1);
        add('cabinet', 35.94, 12, -1);
        add('cabinet', 47.92, 4.55, -1);
        add('cabinet', 47.92, 6.53, -1);
        add('cabinet', 47.92, 8.51, -1);
        add('worktop', 43.4, 9.8, 1);
        break;
    }
  }

  function draw(kind, K, solid, col, row) {
    // Keep flat panels and fittings flat at every tier. Use bevels only on exposed edges.
    const box = (material,x,y,z,w,h,d,color) => K.g(material).boxFaces(x,y,z,w,h,d,color,1,'nsewud');
    function stool(x, z) {
      K.cyl('plastic',x,.45,z,.18,.17,.045,12,0x536965,1);
      for (const side of [-1,1]) {
        for (const front of [-1,1]) {
          K.rod('metal',x+side*.14,.02,z+front*.14,x+side*.095,.46,z+front*.095,.015,.014,6,steel,1);
        }
        box('metal',x+side*.12,.16,z,.022,.022,.24,steel);
      }
      solid(x,z,.36,.36,.495);
    }

    function bench(width, depth, h, sink, base) {
      if (sink) {
        const x = -width/2+.33, sw = .35, sd = .30;
        // Four pieces of phenolic laminate surround a recessed sink.
        for (const [a,b] of [[-width/2,x-sw/2],[x+sw/2,width/2]]) {
          box('plastic',(a+b)/2,h-.022,0,b-a,.044,depth,top);
        }
        for (const side of [-1,1]) {
          box('plastic',x,h-.022,side*(depth+sd)/4,sw,.044,(depth-sd)/2,top);
          box('metal',x,h-.08,side*sd/2,sw,.14,.022,steel);
          box('metal',x+side*sw/2,h-.08,0,.022,.14,sd,steel);
        }
        box('metal',x,h-.145,0,sw,.023,sd,0x596566);
        K.cyl('metal',x,h-.132,0,.027,.027,.008,10,0x313c3f,1);
        K.rod('metal',x,h,-.29,x,h+.23,-.29,.022,.017,8,steel,1);
        K.rod('metal',x,h+.23,-.29,x,h+.23,-.108,.017,.014,8,steel,1);
        K.rod('metal',x,h+.23,-.108,x,h+.18,-.108,.014,.014,8,steel,1);
        box('plastic',x+.093,h+.026,-.28,.09,.055,.07,rail);
        solid(x,-.20,.14,.23,h+.25,h);
      } else {
        K.bevel('plastic',0,h-.026,0,width,.052,depth,top,1,.012);
      }
      const inset = width/2-.13;
      for (const x of [-inset,inset]) {
        for (const z of [-depth*.37,depth*.37]) box('metal',x,(h-.05)/2,z,.052,h-.05,.054,rail);
        box('metal',x,.18,0,.046,.04,depth*.74,rail);
      }
      box('metal',0,.17,-depth*.37,width-.22,.046,.046,rail);
      box('metal',0,h-.089,-depth*.34,width-.19,.09,.055,rail);
      // Recessed cabinet on the service side leaves knee room for the two stools.
      if (base) {
        const w = base === 'full' ? width-.14 : .47, x = base === 'full' ? 0 : -width/2+.31;
        box('metal',x,.43,-.025,w,.70,depth-.12,enamel);
        for (const j of [-1,1]) {
          box('plastic',x+j*w*.24,.43,depth/2-.061,w*.46,.65,.024,0xa5b5b0);
          box('metal',x+j*.06,.63,depth/2-.039,.058,.021,.026,steel);
        }
      }
      solid(0,0,width,depth,h);
    }

    function supply(x, y, z) {
      box('plastic',x,y+.08,z,.43,.044,.28,rail);
      box('plastic',x,y+.016,z,.43,.032,.28,rail);
      for (const side of [-1,1]) box('metal',x+side*.2,y+.045,z,.026,.08,.27,steel);
      for (let i = 0; i < 4; i++) {
        K.cyl('glass',x-.14+i*.093,y+.024,z,.021,.023,.15+(i%2)*.035,8,0xb6d5cb,1);
      }
    }

    switch (kind) {
      case 'dry':
      case 'wet':
        bench(benchWidth, benchDepth, .90, kind === 'wet', kind === 'wet' ? 'sink' : '');
        stool(-.49,.79);
        stool(.49,.79);
        if (kind === 'dry') {
          box('metal',0,.923,-.302,.62,.083,.145,rail);
          for (const x of [-.18,.04,.23]) box('plastic',x,.927,-.224,.085,.049,.018,0x212d2f);
        } else if ((col + row) % 3 === 0) {
          supply(.72,.90,-.23);
        }
        break;
      case 'demonstration':
      case 'wetDemo':
      case 'musicDesk':
        bench(2.24,.84,.91,kind === 'wetDemo','full');
        if (kind !== 'demonstration') {
          box('paper',.32,.923,.06,.40,.025,.30,0x566958);
          box('paper',.32,.94,.06,.36,.012,.27,0xe3dcc8);
        }
        break;
      case 'study':
        bench(2.50,1.04,.90,false,'');
        for (const x of [-.56,.56]) for (const z of [-.85,.85]) stool(x,z);
        box('wood',0,.919,0,.86,.038,.64,0xa88d64);
        box('paper',.01,.943,0,.78,.01,.56,0xb0b795);
        break;
      case 'worktop':
      case 'wash':
        bench(2.44,.70,.92,kind === 'wash','full');
        if (kind === 'wash') box('metal',.62,.932,0,.78,.024,.41,steel);
        break;
      case 'cabinet': {
        const width = 1.58, depth = .52, height = 1.91, front = .234;
        box('metal',0,.96,-.242,width,1.90,.035,rail);
        for (const x of [-.77,0,.77]) box('metal',x,.96,0,.042,1.90,depth,enamel);
        for (const y of [.065,.74,1.15,1.54,1.89]) box('metal',0,y,0,width,.04,depth,enamel);
        for (const x of [-.39,.39]) {
          box('metal',x,.398,front,.736,.64,.038,0x9fafab);
          for (const edge of [-1,1]) box('metal',x+edge*.358,1.32,front,.028,1.10,.035,rail);
          for (const y of [.769,1.865]) box('metal',x,y,front,.73,.035,.035,rail);
          box('glass',x,1.32,front-.008,.70,1.075,.014,0xc0d7cd);
          for (const y of [.56,1.14]) box('metal',x-Math.sign(x)*.23,y,front+.032,.087,.025,.044,steel);
          box('plastic',x,1.26,-.04,.46,.18,.31,x<0 ? 0x617a77 : 0x8d7158);
          box('paper',x,1.28,.119,.21,.065,.009,0xded9bf);
        }
        supply(.35,.76,-.014);
        box('plastic',-.36,.83,-.032,.48,.13,.34,0x73858a);
        solid(0,0,width,depth,height);
        break;
      }
      case 'hood':
        K.asset('fume_hood',0,0,0,0);
        solid(0,0,1.90,.90,2.52);
        break;
      case 'board':
        box('metal',0,1.64,0,2.58,1.14,.072,rail);
        box('plastic',0,1.64,.045,2.47,1.03,.021,0x3c5c55);
        box('metal',0,1.082,.077,2.40,.024,.10,steel);
        box('paper',.69,1.108,.086,.06,.032,.025,0xdfdbc9);
        break;
      case 'studentPC':
        K.asset('desk_computer',0,0,0,0);
        K.asset('chair_office',0,0,.48,0);
        solid(0,-.025,.94,.66,.77);
        solid(0,-.28,.94,.08,1.42,.77);
        solid(0,.48,.54,.52,.51);
        solid(0,.715,.45,.09,1.11,.51);
        break;
      case 'map':
        K.asset('map_stand',0,0,0,0);
        solid(0,0,1.76,.65,1.91);
        break;
      case 'piano':
        K.asset('piano_upright',0,0,0,0);
        K.asset('piano_bench',0,0,.72,0);
        solid(0,0,1.48,.64,1.28);
        solid(0,.72,.62,.35,.48);
        break;
      case 'musicStand':
        K.cyl('metal',0,0,0,.20,.17,.045,10,steel,1);
        K.cyl('metal',0,.044,0,.021,.018,1.04,8,steel,1);
        K.bevel('metal',0,1.11,0,.51,.34,.048,0x455054,1,.01);
        box('paper',0,1.12,.029,.40,.255,.013,0xd9d2b9);
        box('metal',0,.954,.048,.47,.03,.095,steel);
        solid(0,0,.42,.40,1.29);
        stool(0,.73);
        break;
    }
  }

  function arrange(rooms) {
    for (let floor = 1; floor <= 5; floor++) {
      const room = rooms['lab'+floor];
      window.NativeFurniture.clear(room, ['q','l','n','x']);
      plan(room);
    }
  }

  return {arrange};
})();

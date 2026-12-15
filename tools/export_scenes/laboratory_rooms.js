// Clear spans of the five original laboratory bays. Doors remain on the south wall.
window.NativeLabs = (() => {
  const bays = [[1,9], [11,18], [20,27], [29,36], [38,48]];
  const top = 0x373e40, enamel = 0xbec5bb, rail = 0x507275, steel = 0x8b989c;
  const benchWidth = 2.30, benchDepth = .86;
  const tiles = {dry:'q', wet:'l', demonstration:'K', wetDemo:'K', musicDesk:'K', map:'x', piano:'p', studentPC:'n'};
  const glass = {type:'glass', point:[-.39,.76,.075], handle:[-.16,1.14,.268], stand:[-.18,0,1.43]};
  const open = (x, y, z, edge) => ({type:'surface', point:[x,y,z], stand:[x,0,edge+1.20]});
  const surfaces = {
    dry:open(.86,.90,.13,.43), wet:open(.84,.90,.14,.43), worktop:open(.40,.92,.14,.35),
    study:open(1.0,.90,.16,.52), demonstration:open(.61,.91,.14,.42), musicDesk:open(-.60,.91,.14,.42),
    usb:{...open(.53,.95,.10,.35), fixed:'usb', sign:[.49,1.086,-.24]},
  };

  function plan(room) {
    function add(kind, col, row, turn = 0) {
      window.NativeFurniture.place(room, draw, kind, col, row, turn, tiles[kind] || 'o');
    }
    function mark(col, row, id, label, spec) {
      window.NativeFurniture.site(room,col,row,{...spec,id,label});
    }
    function teachingBay(bay, kind, positions = [4.1,6.65,9.2,11.75], readingGap = -1, cabinet = true) {
      const [left, right] = bays[bay];
      for (const row of positions) {
        if (row !== readingGap) add(kind, left+1.60, row);
        add(kind, left+5.65, row);
      }
      add('board', right+.38, 2.1, -1);
      if (cabinet) add('cabinet', left+1.65, 13.98, 2);
    }
    switch (room.id) {
      case 'lab1':
        // Leave the wall exhibit's full approach in the western physics room.
        teachingBay(0, 'dry', [4.1,6.65,9.2,11.75], 9.2);
        add('worktop', 4.65, 1.36);
        teachingBay(1, 'dry', [4.55,7.15,9.75,12.15], -1, false);
        // Keep the approach in front of the main apparatus clear for its animations.
        add('demonstration', 25, 1);
        add('dry', 21.65, 5.2);
        add('dry', 21.65, 8.8);
        add('cabinet', 21.85, 13.95, 2);
        add('cabinet', 26.5, 13.95, 2);
        teachingBay(3, 'dry', undefined, -1, false);
        add('worktop', 32.6, 1.4);
        add('worktop', 41.8, 4.2);
        add('worktop', 43.4, 8.55, 1);
        add('cabinet', 47.87, 5.1, -1);
        add('cabinet', 47.87, 7, -1);
        mark(47.87,5.1,'prep-glass-north','准备区器材柜',glass);
        mark(47.87,7,'prep-glass-south','准备区器材柜',glass);
        mark(41.8,4.2,'prep-workbench','准备区工作台',surfaces.worktop);
        mark(43.4,8.55,'prep-service-table','准备区器材台',surfaces.worktop);
        mark(4.65,1.36,'physics-workbench','物理室工作台',surfaces.worktop);
        mark(25,1,'demo-surface','演示台',surfaces.demonstration);
        mark(32.6,1.4,'east-workbench','物理室工作台',surfaces.worktop);
        mark(12.6,7.15,'measurement-bench','测量实验台',surfaces.dry);
        break;
      case 'lab2':
        teachingBay(0, 'wet', [4.2,6.8,9.4,11.9]);
        add('wash', 1.07, 12.9, 1);
        add('worktop', 4.65, 1.36);
        teachingBay(1, 'wet', [4.55,7.15,9.91,12.15], -1, false);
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
        mark(47.95,8.1,'prep-glass-east','化学准备间器材柜',glass);
        mark(38.08,5.3,'prep-glass-west','化学准备间器材柜',glass);
        mark(43.7,9.9,'prep-workbench','准备间工作台',surfaces.worktop);
        mark(42.45,5.05,'prep-wet-bench','准备间水槽台',surfaces.wet);
        mark(4.65,1.36,'west-workbench','理化工作台',surfaces.worktop);
        mark(12.68,1.38,'center-workbench','理化工作台',surfaces.worktop);
        mark(32.65,1.36,'east-workbench','理化工作台',surfaces.worktop);
        break;
      case 'lab3':
        // Paired computer stations, cross aisles and room to stand behind each row.
        // The first row leaves a larger open area beside the teaching station.
        for (const col of [3,4, 14,15, 19,20, 24,25, 29,30]) add('studentPC', col, 4);
        for (const row of [6,9,12]) {
          for (const col of [3,4, 8,9, 13,14, 19,20, 24,25, 29,30]) add('studentPC', col, row);
        }
        add('cabinet', 1.08, 5, 1);
        add('cabinet', 1.08, 8, 1);
        add('cabinet', 32.92, 10.95, -1);
        add('worktop', 8.4, 2.36);
        add('worktop', 27.6, 13.88, 2);
        // Leave the locked network-centre door and its live consoles in place.
        add('worktop', 47.83, 9.3, -1);
        mark(1.08,5,'computer-glass-a','计算机教室配件柜',glass);
        mark(1.08,8,'computer-glass-b','计算机教室配件柜',glass);
        mark(32.92,10.95,'computer-glass-east','计算机教室器材柜',glass);
        mark(8.4,2.36,'computer-service-front','计算机教室检修台',surfaces.worktop);
        mark(27.6,13.88,'computer-service-rear','计算机教室检修台',surfaces.worktop);
        mark(47.83,9.3,'access-usb','门禁资料',surfaces.usb);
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
        // Biology and preparation are set up for small groups and shared instruments.
        teachingBay(3, 'wet', [4.6,7.65,10.7]);
        add('worktop', 32.55, 1.4);
        add('wash', 47.92, 6.3, -1);
        add('cabinet', 47.98, 9.8, -1);
        add('study', 42, 5.5);
        add('study', 43.5, 9.15);
        mark(2.4,13.98,'geography-glass','地理器材柜',glass);
        mark(47.98,9.8,'biology-glass','生物器材柜',glass);
        mark(4.3,6.4,'geography-survey','地理测绘台',surfaces.study);
        mark(15.38,10.5,'geography-maps','地理图册台',surfaces.study);
        mark(22.3,7.1,'geography-study','地理资料台',surfaces.study);
        mark(32.55,1.4,'biology-workbench','生物工作台',surfaces.worktop);
        mark(42,5.5,'biology-study','生物准备台',surfaces.study);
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
        add('cabinetBank', 47.92, 6.53, -1);
        add('worktop', 43.4, 9.8, 1);
        add('worktop', 30.48, 11.2, 1);
        mark(17.55,13.95,'music-glass','音乐器材柜',glass);
        mark(47.92,6.53,'prep-bank','东器材间组合柜',glass);
        mark(25,1,'music-lectern','音乐教学台',surfaces.musicDesk);
        mark(30.48,11.2,'instrument-service','器材维护台',surfaces.worktop);
        mark(43.4,9.8,'prep-workbench','东器材间工作台',surfaces.worktop);
        break;
    }
  }

  function draw(kind, K, solid, col, row, site, part) {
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

    function equipmentCabinet(offset, searchable) {
      const width = 1.58, depth = .52, height = 1.91, front = .234;
      box('metal',offset,.96,-.242,width,1.90,.035,rail);
      if (searchable) solid(offset,-.242,width,.035,height);
      for (const x of [-.77,0,.77]) {
        box('metal',x+offset,.96,0,.042,1.90,depth,enamel);
        if (searchable) solid(x+offset,0,.042,depth,height);
      }
      for (const y of [.065,.74,1.15,1.54,1.89]) {
        box('metal',offset,y,0,width,.04,depth,enamel);
        if (searchable) solid(offset,0,width,depth,y+.02,y-.02);
      }
      for (const side of [-1,1]) {
        const x = offset+side*.39, hinge = offset+side*.754;
        const panels = leaf => {
          const panel = (material,a,y,z,w,h,d,color) => leaf.g(material).boxFaces(a,y,z,w,h,d,color,1,'nsewud');
          panel('metal',x,.398,front,.736,.64,.038,0x9fafab);
          for (const edge of [-1,1]) panel('metal',x+edge*.358,1.32,front,.028,1.10,.035,rail);
          for (const y of [.769,1.865]) panel('metal',x,y,front,.73,.035,.035,rail);
          for (const y of [.56,1.14]) panel('metal',x-side*.23,y,front+.032,.087,.025,.044,steel);
          if (!searchable) { panel('glass',x,1.32,front-.008,.70,1.075,.014,0xc0d7cd); return; }
          const T = window.THREE;
          const pane = new T.Mesh(new T.BoxGeometry(.70,1.075,.009),
            new T.MeshStandardMaterial({name:'equipment_glass',color:0xb8d9d3,transparent:true,opacity:.22,roughness:.32}));
          pane.position.set(x+leaf.T.x,1.32,front+leaf.T.z);
          return pane;
        };
        if (searchable) part(side < 0 ? 'left' : 'right',hinge,front,
          [x-hinge,.963,0,.736,1.77,.042],{turn:side*Math.PI/2},panels);
        else panels(K);
        box('plastic',x,1.26,-.04,.46,.18,.31,x<offset ? 0x617a77 : 0x8d7158);
        box('paper',x,1.28,.119,.21,.065,.009,0xded9bf);
      }
      supply(offset+.35,.76,-.014);
      if (searchable) solid(offset+.35,0,.62,.43,1.15,.76);
      else {
        box('plastic',offset-.36,.83,-.032,.48,.13,.34,0x73858a);
        solid(offset,0,width,depth,height);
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
        if (site?.fixed === 'usb') {
          // A shallow, unobstructed tray set aside for the access-control drive.
          box('plastic',.53,.935,.10,.39,.03,.29,rail);
          box('metal',.49,1.085,-.266,.58,.19,.034,steel);
          solid(.53,.10,.39,.29,.95,.92);
        }
        if (kind === 'wash') box('metal',.62,.932,0,.78,.024,.41,steel);
        break;
      case 'cabinet':
        equipmentCabinet(0,!!site);
        break;
      case 'cabinetBank':
        for (const x of [-1.60,0,1.60]) equipmentCabinet(x,x===0);
        box('metal',0,.047,0,4.78,.087,.56,rail);
        box('metal',0,1.905,0,4.78,.06,.55,rail);
        solid(0,0,4.78,.56,.091);
        break;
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

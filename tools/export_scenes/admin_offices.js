// Each office opens onto the south corridor. Coordinates are floor tiles,
// with x measured from the first clear column of the office.
window.NativeOffices = (() => {
  const plans = {
    clinic: [['desk', 2.5, 5.7], ['cabinet', .05, 4, 1], ['waiting', 1.4, 10.9, 1]],
    reception: [['counter', 3.55, 4.6, 2], ['files', 6.18, 3.15, -1],
      ['forms', 6.08, 7.2, -1], ['waiting', 5.9, 11.65, -1]],
    staff: [['computerIsland', 3.2, 5.15], ['island', 3.2, 10.15],
      ['files', .02, 2.8, 1], ['mail', 6.02, 13.45, -1]],
    paperwork: [['island', 3.2, 5.15], ['island', 3.2, 10.15],
      ['files', .03, 2.85, 1], ['mail', 6.02, 13.45, -1]],
    records: [['archive', .07, 4.15, 1], ['archive', .07, 6.3, 1], ['archive', .07, 8.45, 1],
      ['files', 5.95, 5.1, -1], ['files', 5.95, 7.22, -1], ['filing', 3.38, 11.55]],
    meeting: [['meeting', 3.15, 7.4, 1], ['flipchart', 3.15, 3.05],
      ['files', 5.95, 2.45, -1], ['credenza', .12, 12.65, 1]],
    principal: [['executive', 4, 4.65, 2], ['credenza', 6.9, 5.5, -1],
      ['officeAwards', .04, 4.95, 1], ['cabinet', 5.45, 2], ['plant', .4, 2.25],
      ['settee', 1.05, 10.82, 1], ['coffee', 4, 10.82], ['settee', 6.6, 10.82, -1],
      ['rug', 3.95, 11.55], ['plant', 6.92, 13.32]],
    registry: [['counter', 3.8, 8.1], ['mail', .05, 5.65, 1], ['files', 6, 5, -1],
      ['forms', 6, 10.7, -1], ['waiting', .2, 12.45, 1]]
  };
  const floors = [
    ['clinic', 'reception', 'records', 'paperwork', 'meeting', 'registry'],
    [null, 'meeting', 'staff', 'records', 'reception', 'paperwork'],
    ['records', 'paperwork', 'meeting', 'registry', 'staff', 'reception'],
    ['staff', 'meeting', 'reception', 'paperwork', 'registry', 'records'],
    ['principal', 'reception', 'meeting', 'records', 'staff', 'meeting'],
  ];
  const columns = [1, 10, 18, 26, 34, 42];
  const tiles = {desk:'d', lending:'d', filing:'d', files:'R', cabinet:'f', archive:'R', credenza:'d',
    officeComputer:'K', executive:'d', island:'d', computerIsland:'d', counter:'d'};
  // Bay, furniture index within that bay, stable site ID, label and optional item.
  const loot = [
    [[0,0,'clinic-drawer','医务室抽屉'],[0,1,'clinic-cabinet','医务室药柜'],
      [1,0,'reception-drawer','接待台抽屉'],[1,2,'reception-forms','接待登记台'],
      [2,0,'archive-a','档案架'],[2,1,'archive-b','档案架'],[3,0,'paperwork-drawer','文书室抽屉'],
      [5,1,'registry-mail','收发架']],
    [[1,3,'meeting-cabinet','会议边柜'],[2,0,'staff-drawer-a','教职工抽屉'],[2,1,'staff-drawer-b','教职工抽屉'],
      [2,3,'staff-mail','教职工收发架'],[3,3,'records-files','档案柜开放格'],[5,1,'paperwork-drawer','文书室抽屉']],
    [[0,0,'archive-a','档案架'],[0,1,'archive-b','档案架'],[0,5,'records-drawer','档案登记桌抽屉'],
      [1,0,'paperwork-drawer','文书室抽屉'],[2,3,'meeting-cabinet','会议边柜'],
      [3,1,'registry-mail','收发架'],[4,1,'staff-drawer','教职工抽屉'],[5,2,'reception-forms','接待登记台']],
    [[0,0,'staff-drawer','教职工抽屉'],[1,3,'meeting-cabinet','会议边柜'],[2,2,'reception-forms','接待登记台'],
      [3,1,'paperwork-drawer','文书室抽屉'],[4,1,'registry-mail','收发架'],[5,1,'archive','档案架']],
    [[0,0,'principal-drawer','校长主桌抽屉','key'],[0,1,'principal-side-cabinet','校长室侧柜','roomkey'],
      [0,3,'principal-files','校长室文件柜','atlas'],[1,0,'reception-drawer','接待台抽屉'],
      [2,3,'meeting-cabinet','会议边柜'],[3,1,'archive','档案架'],[4,1,'staff-drawer','教职工抽屉']],
  ];
  const drawer = (x, z, depth) => ({
    type:'drawer', point:[x,.497,z+depth/2+.24], handle:[x,.574,z+depth/2+.026], stand:[x,0,z+depth/2+1.05],
  });
  const cabinet = (x, y, z, handleY) => ({
    type:'cabinet', point:[x,y,z-.13], handle:[.095,handleY,z+.044], stand:[0,0,z+1.20],
  });
  const open = (x, y, z, edge) => ({type:'surface', point:[x,y,z], stand:[x,0,edge+1.20]});
  const sites = {
    desk:drawer(-.55,0,.69), filing:drawer(-.55,0,.69), executive:drawer(-.89,.023,.84),
    island:drawer(-.64,.445,.61), computerIsland:drawer(-.64,.445,.61),
    counter:drawer(.80,.015,.62), credenza:cabinet(.39,.64,.26,.65), cabinet:cabinet(.19,.86,.25,1.02),
    archive:open(0,.6475,.05,.28), mail:open(0,.7875,.04,.20),
    forms:open(.55,.91,.155,.325), files:open(0,.629,.04,.215),
  };

  function arrange(rooms) {
    floors.forEach((floor, index) => {
      const room = rooms['admin'+(index + 1)];
      window.NativeFurniture.clear(room, ['d']);
      function add(kind, x, y, turn = 0) {
        window.NativeFurniture.place(room, draw, kind, x, y, turn, tiles[kind] || 'o');
      }
      floor.forEach((plan, bay) => {
        if (!plan) return; // The broadcast studio has equipment and doors of its own.
        for (const [kind, dx, y, turn] of plans[plan]) add(kind, columns[bay]+dx, y, turn);
      });
      for (const [bay, piece, id, label, fixed] of loot[index]) {
        const [kind, dx, row] = plans[floor[bay]][piece];
        window.NativeFurniture.site(room, columns[bay]+dx, row, {...sites[kind],id,label,...(fixed && {fixed})});
      }
      // Keep the existing interaction cells for the report desk, tags and lending card.
      add('officeComputer', 26.48, 1.27);
      if (index === 0) {
        add('cabinet', 46, 2);
        add('plant', 15.85, 1.14);
      }
      if (index === 2) {
        add('lending', 7.98, 1.88, -1);
        add('filing', 30, 3);
      }
    });
  }

  function draw(kind, K, solid, x, y, site, part) {
    const walnut = 0x654a38, veneer = 0x997255, brass = 0xa08859;
    // Keep flat panels and fittings flat at every tier. Use bevels only on exposed edges.
    const box = (material,x,y,z,w,h,d,color) => K.g(material).boxFaces(x,y,z,w,h,d,color,1,'nsewud');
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
    function centerDesk(width, depth, h, color, frame, x = 0, z = 0, back = -1) {
      K.bevel('wood', x,h-.031,z,width,.062,depth,color,1,.014);
      for (const side of [-1,1]) {
        box('wood',x+side*(width/2-.105),h*.46,z,.054,h-.065,depth-.105,frame);
      }
      if (back) box('wood',x,h*.48,z+back*(depth/2-.085),width-.21,h*.48,.043,frame);
      solid(x,z,width,depth,h,site?.type === 'drawer' ? h-.062 : 0);
    }
    function drawers(x, z, depth, color, searchable = false) {
      const face = z+depth/2;
      box('wood',x,searchable ? .236 : .349,z,.46,searchable ? .424 : .65,depth,color);
      for (let j = 0; j < (searchable ? 2 : 3); j++) {
        box('wood',x,.15+.192*j,z+depth/2,.425,.171,.028,color);
        box('metal',x,.19+.192*j,z+depth/2+.022,.16,.02,.024,0x514e44);
      }
      if (!searchable) return;
      for (const side of [-1,1]) box('wood',x+side*.222,.552,z,.023,.206,depth,color);
      box('wood',x,.552,z-depth/2,.43,.206,.03,color);
      part('tray',x,face,[0,.535,0,.422,.168,.032],{slide:.43}, tray => {
        const panel = (mat,a,h,b,w,t,d,c) => tray.g(mat).boxFaces(a,h,b,w,t,d,c,1,'nsewud');
        panel('wood',x,.535,face,.422,.168,.028,color);
        panel('metal',x,.574,face+.024,.16,.025,.025,brass);
        panel('wood',x,.483,face-.194,.412,.028,.406,veneer);
        for (const side of [-1,1]) panel('wood',x+side*.195,.526,face-.194,.024,.073,.40,color);
        panel('wood',x,.526,face-.39,.39,.073,.023,color);
      });
    }
    function openingCabinet(width, depth, height, front, shelf, bottom, handle) {
      const side = width/2-.014;
      const leaf = (width-.068)/2, doorH = height-bottom-.052;
      const topY = height-.028;
      box('wood',0,(height+bottom)/2,-depth/2+.016,width,height-bottom,.032,walnut);
      solid(0,-depth/2+.016,width,.032,height,bottom);
      for (const s of [-1,1]) {
        box('wood',s*side,(height+bottom)/2,0,.035,height-bottom,depth,walnut);
        solid(s*side,0,.035,depth,height,bottom);
      }
      box('wood',0,bottom/2,0,width,bottom,depth,walnut);
      solid(0,0,width,depth,bottom);
      for (const h of [shelf, topY]) {
        box('wood',0,h-.018,0,width,.036,depth,veneer);
        solid(0,0,width,depth,h,h-.036);
      }
      for (const s of [-1,1]) {
        const hinge = s*(width/2-.03), x = hinge-s*leaf/2, y = bottom+doorH/2;
        part(s < 0 ? 'left' : 'right', hinge, front,
          [x-hinge,y,0,leaf,doorH,.044], {turn:s*Math.PI/2}, door => {
            door.g('wood').boxFaces(x,y,front,leaf,doorH,.034,veneer,1,'nsewud');
            door.g('metal').boxFaces(s*.095,handle,front+.025,.08,.025,.034,brass,1,'nsewud');
          });
      }
    }
    function computer(x, z, h) {
      // Office PC, including keyboard, cable channel, monitor and adjustable foot.
      box('plastic',x,h+.013,z,.29,.026,.21,0x354144);
      box('metal',x,h+.14,z-.02,.058,.23,.045,0x464e4b);
      K.bevel('plastic',x,h+.355,z-.038,.53,.344,.05,0x344144,1,.010);
      box('glass',x,h+.365,z-.007,.488,.284,.014,0x4b6267);
      box('plastic',x+.015,h+.017,z+.266,.43,.032,.14,0x454e4d);
      for (const side of [-1,1]) box('plastic',x+side*.105,h+.035,z+.269,.181,.016,.114,0x5b6360);
      box('plastic',x+.28,h+.019,z+.235,.06,.034,.082,0x3b4746);
      solid(x,z-.038,.53,.055,h+.527,h+.18);
    }
    function seating(width, depth, tint) {
      K.bevel('wood',0,.21,0,width,.24,depth,walnut,1,.025);
      K.bevel('fabric',0,.34,0,width,.26,depth,tint,1,.045);
      const cushions = width > 1.4 ? [-width*.222,width*.222] : [0];
      for (const x of cushions) {
        K.bevel('fabric',x,.45,.032,width/cushions.length-.155,.123,depth-.23,tint,1,.039);
        K.bevel('fabric',x,.685,-depth*.35,width/cushions.length-.155,.47,.18,tint,1,.046);
      }
      for (const side of [-1,1]) {
        K.bevel('fabric',side*(width/2-.066),.52,0,.137,.30,depth-.015,tint,1,.038);
        for (const z of [-depth*.36,depth*.36]) box('wood',side*(width/2-.10),.065,z,.071,.13,.081,walnut);
      }
    }
    function inFrame(x, z, turn, draw) {
      const old = K.sub(x,z,turn);
      draw();
      K.restore(old);
    }
    switch (kind) {
      case 'island':
      case 'computerIsland':
        // Two back-to-back workstations share a cable divider and face the cross aisles.
        for (const z of [-.43,.43]) {
          const dir = Math.sign(z);
          centerDesk(1.84,.82,.765,0xb5a38b,0x8d8374,0,z,-dir);
          chair(0,z+dir*.76,dir < 0 ? Math.PI : 0);
          if (kind === 'computerIsland' && dir > 0) computer(-.32,.23,.765);
          else papers(.24,.765,z+dir*.10);
          inFrame(0,z,dir < 0 ? Math.PI : 0,() => drawers(-.64,.015,.61,0x9e907d,site && dir>0));
        }
        box('metal',0,.94,0,1.85,.36,.054,0x757f7b);
        box('fabric',0,.97,0,1.76,.30,.060,0x637a76);
        solid(0,0,1.85,.06,1.12,.76);
        break;
      case 'counter':
        centerDesk(2.55,.88,.91,0xb99d7d,0x8c7968);
        if (site) drawers(.80,.015,.62,0x9f8568,true);
        box('wood',0,.59,-.39,2.50,.59,.072,0xa58a70);
        K.bevel('wood',0,.985,-.33,2.57,.083,.29,0xc0a082,1,.013);
        papers(.59,1.027,-.33);
        box('metal',-.64,.924,.075,.41,.025,.29,0x687471);
        chair(-.49,.84);
        solid(0,-.33,2.57,.29,1.027,.91);
        break;
      case 'officeComputer':
        centerDesk(1.86,.89,.767,0xa8947b,0x7c7165);
        drawers(-.58,0,.68,0x96816d);
        computer(-.37,-.21,.767);
        papers(.46,.767,.05);
        chair(.11,.81);
        break;
      case 'executive':
        centerDesk(2.67,1.04,.79,veneer,walnut);
        box('wood',0,.45,-.432,2.46,.626,.127,walnut);
        box('wood',0,.465,-.507,1.97,.36,.035,0x77573d);
        for (const at of [-1.15,1.15]) box('metal',at,.466,-.501,.022,.57,.031,brass);
        drawers(-.89,.023,.84,walnut,!!site);
        drawers(.89,.023,.84,walnut);
        box('plastic',0,.801,.077,1.12,.021,.58,0x383933);
        papers(.66,.79,-.19);
        K.rod('metal',-.59,.8,-.245,-.59,1.166,-.245,.015,.012,8,brass,1);
        K.rod('metal',-.59,1.166,-.245,-.37,1.166,-.245,.014,.011,8,brass,1);
        K.cyl('metal',-.59,.79,-.245,.083,.075,.028,12,brass,1);
        K.bevel('metal',-.36,1.143,-.245,.29,.081,.129,0x4e6a54,1,.025);
        K.cyl('metal',0,.047,.93,.35,.32,.048,12,0x57554c,1);
        K.cyl('metal',0,.09,.93,.05,.045,.32,10,0x635d52,1);
        K.bevel('fabric',0,.46,.93,.63,.14,.60,0x52423b,1,.035);
        K.bevel('fabric',0,.872,1.18,.64,.72,.16,0x52423b,1,.05);
        for (const x of [-.32,.32]) {
          box('metal',x,.552,1.04,.036,.21,.062,brass);
          K.bevel('fabric',x,.655,.955,.089,.063,.40,0x52423b,1,.022);
        }
        solid(0,.93,.71,.68,.68);
        solid(0,1.18,.64,.16,1.232,.68);
        break;
      case 'credenza':
        if (site) {
          openingCabinet(1.98,.54,.946,.26,.64,.112,.65);
          papers(.51,.946,-.06);
          break;
        }
        K.bevel('wood',0,.47,0,1.98,.84,.52,walnut,1,.025);
        K.bevel('wood',0,.914,0,2.05,.065,.59,veneer,1,.015);
        for (const at of [-.63,0,.63]) {
          box('wood',at,.48,.263,.59,.72,.028,veneer);
          box('metal',at,.65,.29,.095,.018,.026,brass);
        }
        papers(.51,.946,-.06);
        solid(0,0,2.05,.59,.947);
        break;
      case 'officeAwards':
        box('wood',0,1.54,0,2.61,1.18,.09,walnut);
        box('wood',0,1.54,.055,2.49,1.065,.025,veneer);
        for (const at of [-.66,.66]) {
          box('metal',at,1.72,.079,.56,.45,.026,brass);
          box('paper',at,1.72,.096,.50,.389,.012,0xd5c7aa);
          for (const h of [1.67,1.72,1.77]) box('paper',at,h,.105,.31,.012,.005,0x8a8170);
        }
        box('wood',0,1.153,.17,2.44,.053,.30,walnut);
        K.lathe('metal',0,1.18,.17,[[.096,0],[.073,.055],[.035,.07],[.036,.21],[.104,.28],[.116,.39],[.10,.39],[.08,.3]],14,brass,1);
        solid(0,.17,2.44,.30,1.18,1.125);
        break;
      case 'plant':
        K.lathe('tile',0,0,0,[[.24,.02],[.26,.06],[.32,.44],[.33,.49],[.29,.49],[.28,.431]],16,0xc8c4ad,1);
        K.cyl('stone',0,.435,0,.276,.276,.012,14,0x554536,1);
        for (const [i, angle] of [0,.95,1.88,2.8,3.72,4.65,5.52].entries()) {
          const sx = Math.cos(angle), sz = Math.sin(angle);
          const height = 1.11 + (i%3)*.18;
          K.rod('wood',0,.45,0,sx*.28,height,sz*.28,.019,.008,6,0x75634b,1);
          for (let j = 0; j < 3; j++) {
            const reach = .22+j*.13, h = height-.10+j*.093;
            const old = K.sub(sx*reach,sz*reach,-angle);
            K.blob('plastic',0,h,0,.218,.068,.091,0x507448+(i%3)*0x080703,1,7,.05,i*3+j);
            K.rod('plastic',-.18,h+.026,0,.18,h+.029,0,.004,.002,4,0x8b9b62,1);
            K.restore(old);
          }
        }
        K.rod('wood',0,.45,0,.043,1.61,-.029,.029,.009,7,0x76634b,1);
        K.blob('plastic',.062,1.583,-.06,.23,.09,.25,0x638650,1,8,.12,62);
        solid(0,0,.65,.65,.49);
        break;
      case 'settee':
        seating(2.35,.87,0x755b4a);
        solid(0,0,2.35,.87,.67);
        solid(0,-.305,2.35,.23,.92,.67);
        break;
      case 'coffee':
        centerDesk(1.55,.72,.43,veneer,walnut,0,0,0);
        papers(.16,.43,-.05);
        K.cyl('tile',-.42,.43,.04,.064,.060,.055,12,0xc7bfa7,1);
        K.cyl('tile',-.25,.43,.04,.064,.061,.057,12,0xd3c8aa,1);
        break;
      case 'rug':
        K.bevel('fabric',0,.014,0,5.37,.020,3.82,0x665854,1,.008);
        for (const side of [-1,1]) {
          box('fabric',side*2.52,.025,0,.071,.004,3.51,0xad9477);
          box('fabric',0,.025,side*1.75,5.11,.004,.071,0xad9477);
          box('fabric',side*2.4,.026,0,.024,.005,3.28,0x978263);
          box('fabric',0,.026,side*1.64,4.83,.005,.024,0x978263);
        }
        break;
      case 'waiting':
        // Two visitors' chairs and a low table of leaflets share a clear approach.
        for (const sx of [-.68, -.02]) {
          K.box('wood', sx, .39, 0, .57, .07, .54, 0x7c6957, 1);
          K.box('fabric', sx, .46, 0, .54, .09, .50, 0x748878, 1);
          K.box('fabric', sx, .73, -.23, .55, .46, .08, 0x6c8074, 1);
          for (const lx of [-.22,.22]) for (const lz of [-.20,.20])
            K.box('wood', sx+lx, .19, lz, .05, .38, .05, 0x7c6957, 1);
          solid(sx, 0, .57, .54, .505);
          solid(sx, -.23, .55, .08, .96, .505);
        }
        K.box('wood', .69, .46, 0, .64, .05, .47, 0xaa926f, 1);
        for (const s of [-1,1]) K.box('wood', .69+.24*s, .22, 0, .045, .44, .36, 0x877259, 1);
        papers(.69,.485,0);
        solid(.69, 0, .64, .47, .485);
        break;
      case 'forms':
        // A standing counter. The two in/out trays are open towards the room.
        K.box('wood', 0, .88, 0, 1.62, .06, .65, 0xaa9377, 1);
        for (const s of [-1,1]) K.box('wood', .72*s, .43, 0, .06, .86, .57, 0x80725e, 1);
        solid(0, 0, 1.62, .65, .91);
        for (const h of [.93,1.04]) {
          K.box('metal', -.45,h,0,.44,.018,.32,0x555f61,1);
          for (const s of [-1,1]) K.box('metal', -.45+.21*s,h+.05,0,.015,.10,.32,0x707a79,1);
          papers(-.45,h+.009,0);
        }
        solid(-.45, 0, .44, .32, 1.14, .91);
        papers(.18,.91,.02);
        K.box('plastic', .58,.931,-.05,.16,.042,.12,0x854a42,1);
        break;
      case 'mail':
        // Upright mail sorter: individual cells have an open front, a label and filed papers.
        K.box('wood', 0,.76,-.19,1.28,1.52,.04,0x79654f,1);
        for (const sx of [-.62,-.21,.21,.62]) K.box('wood',sx,.76,0,.032,1.52,.40,0x9a8467,1);
        for (const h of [.06,.40,.77,1.14,1.50]) K.box('wood',0,h,0,1.28,.035,.40,0xad9775,1);
        for (const [sx,h] of [[-.41,.40],[0,.40],[.41,.77],[-.41,1.14]]) {
          K.box('paper',sx,h+.05,.015,.32,.065,.29,0xd9c9a4,1);
          K.box('metal',sx,h-.015,.21,.14,.045,.015,0xc4bba1,1);
        }
        if (site) {
          solid(0,0,1.28,.40,.7875);
          solid(0,0,1.28,.40,1.52,1.12);
          for (const sx of [-.42,.42]) solid(sx,0,.37,.40,1.12,.7875);
        } else solid(0,0,1.28,.40,1.52);
        break;
      case 'archive':
        for (const sx of [-.76,.76]) for (const sz of [-.26,.26])
          K.box('metal',sx,.80,sz,.04,1.60,.04,0x646f6d,1);
        for (const h of [.13,.63,1.13,1.58]) K.box('metal',0,h,0,1.56,.035,.56,0x74807b,1);
        for (const h of [.15,.65,1.15]) for (const sx of [-.44,0,.44]) {
          if (site && h === .65 && sx === 0) continue;
          K.box('paper',sx,h+.15,0,.40,.30,.44,0xaf9171,1);
          K.box('paper',sx,h+.31,0,.42,.035,.46,0xc0a07d,1);
          K.box('paper',sx,h+.18,.226,.17,.070,.010,0xe5ddc2,1);
        }
        if (site) {
          solid(0,0,1.56,.56,.6475);
          solid(0,0,1.56,.56,1.60,1.11);
          for (const sx of [-.46,.46]) solid(sx,0,.41,.54,1.11,.6475);
        } else solid(0,0,1.56,.56,1.60);
        break;
      case 'flipchart':
        // Freestanding meeting easel. The schedule faces the long conference table.
        for (const sx of [-.46,.46]) {
          K.box('metal',sx,.86,0,.043,1.66,.043,0x596460,1);
          K.box('metal',sx,.05,0,.085,.07,.51,0x596460,1);
          solid(sx,0,.085,.51,.085);
          solid(sx,0,.043,.043,.86,.085);
        }
        K.box('metal',0,1.31,0,1.17,.90,.056,0x586961,1);
        K.box('paper',0,1.31,.035,1.10,.83,.018,0xe4dfc7,1);
        for (const h of [1.05,1.19,1.33,1.47]) K.box('paper',0,h,.048,.90,.009,.008,0xa4a29a,1);
        for (const sx of [-.22,.17]) K.box('paper',sx,1.28,.048,.008,.57,.009,0x9b9f96,1);
        for (const [sx,h,w] of [[-.29,1.54,.21],[.05,1.40,.24],[.30,1.25,.15]]) {
          K.box('paper',sx,h,.056,w,.022,.007,0x98675a,1);
        }
        solid(0,0,1.17,.085,1.76,.86);
        break;
      case 'lending':
      case 'filing':
      case 'desk':
        centerDesk(1.82,.865,.774,0xb69a74,0x705b48);
        drawers(-.55,0,.69,0x8d745b,!!site);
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
        chair(.10, .82);
        break;
      case 'cabinet':
        if (site) {
          openingCabinet(.88,.53,1.69,.25,.86,.08,1.02);
          break;
        }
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
            if (site && h === .633 && j >= 2 && j <= 5) continue;
            const bx=-.46+j*.110, bh=.315+.035*((j+x+y)%3);
            const tint=[0x46665f,0x596a80,0x9a775f,0xc4b38d][(j+x+y)%4];
            K.box('paper',bx,h+bh/2,-.015,.084,bh,.32,tint,1);
            K.box('paper',bx,h+.17,.148,.056,.085,.006,0xded8c9,1);
          }
        }
        if (site) {
          solid(0,0,1.16,.44,.629);
          solid(0,0,1.16,.44,1.74,1.111);
          for (const sx of [-.43,.43]) solid(sx,0,.30,.44,1.111,.629);
        } else solid(0,0,1.16,.44,1.74);
        break;
      case 'meeting':
        centerDesk(3.90,1.30,.782,0xb39a7c,0x817162,0,0,0);
        box('metal',0,.79,0,1.57,.018,.12,0x737f7c);
        papers(-1.15,.782,.25);
        papers(.73,.782,-.23);
        for (const ex of [-1.30,0,1.30]) {
          chair(ex,.99);
          chair(ex,-.99,Math.PI);
        }
        break;
    }
  }
  return {arrange};
})();

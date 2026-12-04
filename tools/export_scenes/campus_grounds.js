/* The blockout, navigation obstacles and five quality tiers share these metre coordinates. */
window.CampusGrounds = (() => {
  const plan = window.NATIVE_CAMPUS_LAYOUT, metres = 2 / 9, terrace = plan.terrace;
  const bounds = [plan.bound.x0, plan.bound.y0, plan.bound.x1, plan.bound.y1].map(n => n * metres);
  function footprint(id) {
    const o = plan.buildings[id];
    return [o.x, o.y, o.x + o.w, o.y + o.h].map(n => n * metres);
  }
  function height(x, z) {
    const s = terrace.stairs;
    if (z >= terrace.edge_z) return terrace.height;
    if (x >= s.x0 && x <= s.x1 && z > s.z0) return terrace.height * (z - s.z0) / (s.z1 - s.z0);
    return 0;
  }
  function difference(r, cut) {
    const [x,z,u,v] = r, l=Math.max(x,cut[0]), t=Math.max(z,cut[1]), h=Math.min(u,cut[2]), b=Math.min(v,cut[3]);
    if (h <= l || b <= t) return [r];
    return [[x,z,u,t], [x,b,u,v], [x,t,l,b], [h,t,u,b]].filter(q => q[2]>q[0] && q[3]>q[1]);
  }
  function terrain(K) {
    const [x,z,u,v] = bounds, edge = terrace.edge_z, lane = footprint('garage');
    function surface(material, r, y, tint) {
      const [x,z,u,v] = r;
      K.g(material).quad(x,v, u,v, u,z, x,z, y, tint);
    }
    // Tiled surfaces let the resident shell make local cuts without expanding a mesh across campus.
    function tiles(material, r, y, color, cuts=[]) {
      const step = 8;
      for (let xx=r[0]; xx<r[2]; xx+=step) for (let zz=r[1]; zz<r[3]; zz+=step) {
        let parts=[[xx,zz,Math.min(xx+step,r[2]),Math.min(zz+step,r[3])]];
        for (const cut of cuts) parts=parts.flatMap(q=>difference(q,cut));
        const tint=window.shadeHex(color,.96+.065*window.hash2(Math.round(xx*2),Math.round(zz*3)));
        for (const q of parts) surface(material,q,y,tint);
      }
    }
    tiles('fgrass',[x,z,u,edge],-.018,0x4a6542,[lane]);
    tiles('fgrass',[x,edge,u,v],terrace.height-.018,0x486c46);
    for (const road of plan.roads) {
      const r=road.map(n=>n*metres), y=height((r[0]+r[2])/2,(r[1]+r[3])/2);
      tiles('paving',r,y+.007,0xb7b3a7,[lane]);
    }
    const stairs=terrace.stairs, dz=(stairs.z1-stairs.z0)/stairs.risers;
    for (let i=0;i<stairs.risers;i++) {
      const h=terrace.height*(i+1)/stairs.risers, cz=stairs.z0+(i+.5)*dz;
      K.box('stone',(stairs.x0+stairs.x1)/2,h/2,cz,stairs.x1-stairs.x0,h,dz,0xb5b0a0,1);
      K.box('stone',(stairs.x0+stairs.x1)/2,h+.003,cz-dz/2+.035,stairs.x1-stairs.x0,.006,.07,0xdfd8ba,1);
    }
  }
  function fixtures(K) {
    const solids=[];
    function box(mat,x,y,z,w,h,d,color,collidable=false,kind='fixture') {
      if (K) K.box(mat,x,y,z,w,h,d,color,1);
      if (collidable) solids.push({k:kind,x0:x-w/2,x1:x+w/2,z0:z-d/2,z1:z+d/2,y0:y-h/2,y1:y+h/2});
    }
    function rail(x,z,u,v,ground,retaining=false) {
      const horizontal=Math.abs(u-x)>Math.abs(v-z), width=horizontal?u-x:.16, depth=horizontal?.16:v-z;
      const cx=(x+u)/2, cz=(z+v)/2, n=Math.ceil(Math.hypot(u-x,v-z)/2.8);
      if (retaining) box('stone',cx,ground/2,cz,width,ground,depth,0xa7a393,true,'retaining');
      // Continuous handrail; uprights and the toe rail share its physical line.
      box('metal',cx,ground+1.08,cz,width,.10,depth,0x354a48);
      box('metal',cx,ground+.45,cz,width,.06,depth,0x435552);
      for (let i=0;i<=n;i++) box('metal',x+(u-x)*i/n,ground+.53,z+(v-z)*i/n,.095,1.06,.095,0x45514e);
      solids.push({k:'rail',x0:cx-width/2,x1:cx+width/2,z0:cz-depth/2,z1:cz+depth/2,y0:ground,y1:ground+1.13});
    }
    const [left,,right]=bounds, s=terrace.stairs, edge=terrace.edge_z, top=terrace.height;
    rail(left,edge,s.x0,edge,top,true); rail(s.x1,edge,right,edge,top,true);
    rail(117,45,117,111,0); rail(127,45,127,111,0); rail(53,49,53,108,0);
    const [tx,tz,tu,tv]=footprint('tableTennis');
    for (const x of [tx+(tu-tx)*.28,tx+(tu-tx)*.72]) for (const z of [tz+(tv-tz)*.27,tz+(tv-tz)*.73]) {
      box('metal',x,.735,z,2.74,.05,1.525,0x345b62,true);
      for (const dx of [-.94,.94]) box('metal',x+dx,.35,z,.12,.70,1.23,0x88908a);
      box('fabric',x,.837,z,.035,.153,1.66,0xd6d8cd); box('plain',x,.763,z,2.70,.006,.025,0xd8decf);
    }
    const [px,pz,pu,pv]=footprint('pavilion'), ridge=(pz+pv)/2;
    const bays = Math.ceil((pu - px - .7) / 5.5);
    for (const z of [pz+.3,pv-.3]) for (let i=0;i<=bays;i++)
      box('wood',px+.35+i*(pu-px-.7)/bays,top+1.52,z,.20,3.04,.20,0x745441,true);
    for (const z of [pz+.25,pv-.25]) box('wood',(pu+px)/2,top+2.89,z,pu-px,.30,.25,0x644635);
    for (let slab=0;slab<8;slab++) {
      const z=pz+(slab+.5)*(pv-pz)/8;
      box('roof',(pu+px)/2,top+3.08+.55*(1-Math.abs(z-ridge)/((pv-pz)/2)),z,pu-px+.65,.18,(pv-pz)/8+.08,0x53675e);
    }
    for (const z of [pz+.52,pv-.52]) for (let i=0;i<bays;i++) {
      if (i % 3 === 1) continue; // Open bays allow players to walk through the long pavilion.
      const span = (pu - px - .7) / bays;
      box('wood',px+.35+(i+.5)*span,top+.41,z,span-.50,.12,.45,0x8a664b,true);
    }
    const [ax,az,au,av]=footprint('parcel'), cx=(ax+au)/2;
    box('plaster',cx,1.49,(az+av)/2,au-ax,2.98,av-az,0xc2ae88,true);
    box('roof',cx,3.02,(az+av)/2,au-ax+.38,.16,av-az+.38,0x5a625b);
    for(let i=0;i<8;i++) for(let j=0;j<3;j++) box('metal',ax+1+i*.77,.64+j*.57,av+.045,.72,.51,.10,0x748c83);
    box('metal',au-2.7,1.05,av+.065,1.12,2.10,.11,0x4f625e);
    box('glass',au-2.7,1.51,av+.135,.84,.60,.04,0x8aa5a5);
    box('concrete',79.5,.15,108.5,1.55,.3,1.55,0xacaba1,true);
    box('metal',79.5,4.3,108.5,.13,8.0,.13,0xb1c0c0,true);
    box('fabric',80.32,7.6,108.5,1.50,.90,.04,0x944739);
    // Low planting beds keep the main paths through the garden and the pavilion open.
    for(const [x,z,w,d] of [[80.1,185,4.2,26],[85,199,3.2,13],[76,280,21,3.8],[149,300,34,3.4]]) {
      const y=height(x,z);
      box('stone',x,y+.17,z,w,.34,d,0xa89b84,true); box('fgrass',x,y+.23,z,w-.30,.26,d-.30,0x52794d);
      if (K) for(let i=0;i<18;i++) {
        const xx=x+(window.hash2(i,Math.round(x))-.5)*(w-.45), zz=z+(window.hash2(i,Math.round(z))-.5)*(d-.45);
        K.blob('leaf',xx,y+.41,zz,.21,.23,.2,i%3?0x63764c:0xa47c65,1,5);
      }
    }
    const trees=[[61,64],[98,46],[109,121],[174,101],[67,136],[68,190],[162,161],[171,208],[69,268],[76,294],[92,279],[143,267],[166,283],[165,300],[181,350],[166,381],[82,403]];
    if (K) {
      for(const [x,z] of trees) {
        const y=height(x,z), before=K.sub(x,z,0,y);
        window.buildTree(K,0,0,Math.round(x*3+z),window.Quality.get().lod);
        K.restore(before);
      }
    }
    for (const [x,z] of trees) {
      const y=height(x,z); solids.push({k:'tree',x0:x-.20,x1:x+.20,z0:z-.20,z1:z+.20,y0:y,y1:y+3});
    }
    const lamps=[];
    for(const [x,z] of [[116,35],[127,71],[114,106],[84,131],[151,142],[67,177],[150,210],[63,246],[84,276.4],[163,281],[73,304],[167,305],[91,341],[66,375],[151,404]]) {
      const y=height(x,z); box('metal',x,y+2.05,z,.13,4.10,.13,0x53615c,true);
      box('metal',x+.35,y+4.02,z,.80,.10,.12,0x5a655d);box('emit',x+.65,y+3.92,z,.40,.12,.27,0xffe1a0);
      lamps.push({x:x+.65,y:y+3.88,z});
    }
    return {solids, lamps};
  }
  function track(K,px,pz,w,d) {
    const half=w/2, rz=6, points=[];
    for(const [cx,cz,angle] of [[px+half-rz,pz-d/2+rz,-Math.PI/2],[px+half-rz,pz+d/2-rz,0],
      [px-half+rz,pz+d/2-rz,Math.PI/2],[px-half+rz,pz-d/2+rz,Math.PI]]) {
      for(let i=0;i<=10;i++) points.push([cx,cz,angle+Math.PI*i/20]);
    }
    function ring(inner,outer,y,tint) {
      for(let i=0;i<points.length;i++) {
        const [x,z,a]=points[i], [u,v,b]=points[(i+1)%points.length];
        K.g('court').quad(x+outer*Math.cos(a),z+outer*Math.sin(a),x+inner*Math.cos(a),z+inner*Math.sin(a),
          u+inner*Math.cos(b),v+inner*Math.sin(b),u+outer*Math.cos(b),v+outer*Math.sin(b),y,tint);
      }
    }
    ring(1.9,rz,.025,0x9d5549);
    for(let i=0;i<=4;i++) ring(1.9+i,1.95+i,.028,0xd5cab4);
  }
  function ramp(K,x,z,w,d) {
    const north=z-d/2, south=z+d/2, bottom=3.2;
    const g=K.g('concrete'), x0=x-w/2+.24, x1=x+w/2-.24;
    const normal = Math.hypot(d, bottom);
    g.quadN([x0,0,north],[x0,-bottom,south],[x1,-bottom,south],[x1,0,north],0,d/normal,bottom/normal,0x626862);
    for (const xx of [x-w/2+.12,x+w/2-.12]) {
      K.box('concrete',xx,-1.13,z,.24,4.0,d,0x9b9d90,1);
      K.box('stone',xx,.90,z,.32,.12,d,0xc3c1af,1);
    }
    K.box('dark',x,-1.60,south-.11,w-.48,3.2,.22,0x26302e,1);
    for (let i=0;i<6;i++) K.box('decal',x,-bottom*(i+.8)/7-.005,north+(i+.8)*d/7,1.55,.025,.13,0xd1c485,1);
    for(let i=0;i<12;i++) K.box('metal',x-w/2+.78+(i+.5)*(w-1.56)/12,.86,north+.40,(w-1.56)/12,.09,.07,i%2?0xe0d7ad:0xb95444,1);
  }
  function badminton(K, x, z, width, depth, count) {
    const length = 13.4, span = 6.1, line = .04;
    const slot = width / count, surface = .09;
    K.bevel('court',x,surface/2,z,width,surface,depth,0x4c6d62,1,.03);
    const stripe = (cx, cz, w, d) => K.box('court',cx,surface+.002,cz,w,.004,d,0xe3e5cf,1);
    for (let i = 0; i < count; i++) {
      const centre = x - width/2 + (i+.5)*slot;
      for (const side of [-1,1]) {
        stripe(centre,z+side*(span-line)/2,length,line);
        stripe(centre+side*(length-line)/2,z,line,span);
        stripe(centre+side*1.98,z,line,span);
        stripe(centre+side*4.30,z,(length/2-1.98),line);
        const post = z + side*span/2;
        K.box('metal',centre,surface+.775,post,.075,1.55,.075,0x3d4749,1);
        K.solidM(centre,post,.075,.075,metres);
      }
      K.box('fabric',centre,surface+1.16,z,.017,.76,span,0xb1c1b6,.65);
      K.box('fabric',centre,surface+1.525,z,.025,.05,span,0xe3e5cf,1);
    }
  }
  return {bounds,height,footprint,terrain,fixtures,track,ramp,badminton};
})();

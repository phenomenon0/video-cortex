#version 300 es
// Solar gold holy smite pillar | vfx_stylized/03
// Original study and look provenance: credit.md#shader-vfx_stylized-lib-03-solar-gold-holy-smite-pillar
// David Hoskins hash, Inigo Quilez SDFs and tetrahedral normal,
// Krzysztof Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// CONSTANTS & STYLIZED SOLAR-GOLD PALETTE
// ============================================================================
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.04 + vec2(11.3, 7.1);
        a *= 0.5;
    }
    return v;
}

// ============================================================================
// OCTAGONAL & PRIMITIVE SDFs
// ============================================================================
// Exact 2D regular octagon SDF with apothem r
float sdOctagon(vec2 p, float r) {
    const vec3 k = vec3(-0.9238795325, 0.3826834323, 0.4142135623);
    p = abs(p);
    p -= 2.0 * min(dot(vec2( k.x, k.y), p), 0.0) * vec2( k.x, k.y);
    p -= 2.0 * min(dot(vec2(-k.x, k.y), p), 0.0) * vec2(-k.x, k.y);
    p -= vec2(clamp(p.x, -k.z * r, k.z * r), r);
    return length(p) * sign(p.y);
}

// Extruded hollow octagonal ring with crisp chamfer bevel
float sdOctRing(vec3 p, float r, float halfW, float halfH, float bevel) {
    float d2 = abs(sdOctagon(p.xz, r)) - halfW;
    vec2 w = vec2(d2, abs(p.y) - halfH);
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - bevel;
}

// Extruded solid octagonal slab
float sdOctPrism(vec3 p, float r, float halfH, float bevel) {
    float d2 = sdOctagon(p.xz, r);
    vec2 w = vec2(d2, abs(p.y) - halfH);
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - bevel;
}

// 4-way radial bridge struts connecting double octagonal halo frames
float sdHaloBridges(vec3 p, float rIn, float rOut, float halfW, float halfH) {
    vec2 q = abs(p.xz);
    // Align struts along X and Z axes
    vec2 b1 = vec2(abs(q.x - 0.5 * (rIn + rOut)) - 0.5 * (rOut - rIn), q.y - halfW);
    vec2 b2 = vec2(abs(q.y - 0.5 * (rIn + rOut)) - 0.5 * (rOut - rIn), q.x - halfW);
    float d1 = min(max(b1.x, b1.y), 0.0) + length(max(b1, 0.0));
    float d2 = min(max(b2.x, b2.y), 0.0) + length(max(b2, 0.0));
    float dXZ = min(d1, d2);
    vec2 w = vec2(dXZ, abs(p.y) - halfH);
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - 0.008;
}

// Double-frame floating octagonal halo ring
float sdDoubleHalo(vec3 p, float rOut, float wOut, float rIn, float wIn, float halfH, float ang) {
    vec3 q = p;
    q.xz = rot2(ang) * q.xz;
    float outerR = sdOctRing(q, rOut, wOut, halfH, 0.010);
    float innerR = sdOctRing(q, rIn, wIn, halfH * 0.78, 0.008);
    float bridges = sdHaloBridges(q, rIn, rOut, 0.032, halfH * 0.65);
    vec2 f=abs(q.xz);
    f=vec2(max(f.x,f.y),min(f.x,f.y));
    // Eight lozenge clasps across the open rails.
    vec2 g=abs(rot2(PI/4.)*f);
    f=g.y<f.y?g:f;
    float clasp=(abs(f.x-rOut-.021)*.50+f.y+abs(q.y)*.98-.137)*.655;
    float link=max(max(rIn-f.x,f.x-rOut),max(f.y-.033,abs(q.y)-.03));
    return min(min(outerR, innerR), min(clasp,min(link,bridges)));
}

// ============================================================================
// SCENE MAP
// matId:
//   1.0 = Charcoal ink-grouted arena floor
//   2.0 = Stepped octagonal golden floor pedestal rings
//   3.0 = Recessed glowing golden pedestal channels
//   4.0 = Upper floating octagonal golden double-halo ring
//   5.0 = Lower floating octagonal golden double-halo ring
// ============================================================================
vec2 opMin(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

vec2 mapScene(vec3 p, float tLoop, float openAmt) {
    vec2 res = vec2(100., 1.0); // Ground plane intersected separately

    // Slight rotation offset so an octagon flat face faces the camera cleanly
    vec3 pPed = p;
    pPed.xz = rot2(PI / 8.0) * pPed.xz;

    // 1. Stepped geometric octagonal golden floor pedestal (3 nested rings)
    float rOuter = sdOctRing(pPed - vec3(0.0, 0.125, 0.0), 1.38, 0.115, 0.115, 0.012);
    float rMid   = sdOctRing(pPed - vec3(0.0, 0.145, 0.0), 0.94, 0.098, 0.135, 0.011);
    float rInner = sdOctRing(pPed - vec3(0.0, 0.165, 0.0), 0.56, 0.082, 0.155, 0.010);
    // Subtle outer chamfered foot lip
    float rFoot  = sdOctRing(pPed - vec3(0.0, 0.036, 0.0), 1.48, 0.045, 0.030, 0.006);
    float dPed   = min(min(rOuter, rMid), min(rInner, rFoot));
    res = opMin(res, vec2(dPed, 2.0));

    // Recessed glowing energy bed inside the pedestal between the stepped rings
    float dGlowBed = sdOctPrism(pPed - vec3(0.0, 0.042, 0.0), 1.32, 0.037, 0.005);
    res = opMin(res, vec2(dGlowBed, 3.0));

    // 2. Floating rotating octagonal golden halo rings (seamless 3s loop via octagon symmetry)
    float bobUp = 0.045 * sin(tLoop) + 0.10 * openAmt;
    float bobLo = 0.040 * sin(tLoop + 2.094) + 0.05 * openAmt;
    float haloScale = 1.0 + 0.055 * openAmt + 0.012 * sin(tLoop);

    // Upper double-frame halo ring (rotates +PI/2 over 3s -> 2/8 octagon symmetry = seamless)
    vec3 pUp = p - vec3(0.0, 2.52 + bobUp, 0.0);
    float angUp = tLoop * 0.25 + PI / 8.0;
    float dUpHalo = sdDoubleHalo(pUp, 1.24 * haloScale, 0.078, 0.94 * haloScale, 0.046, 0.058, angUp);
    res = opMin(res, vec2(dUpHalo, 4.0));

    // Lower double-frame halo ring (counter-rotates -PI/2 over 3s -> seamless)
    vec3 pLo = p - vec3(0.0, 1.62 + bobLo, 0.0);
    float angLo = -tLoop * 0.25;
    float dLoHalo = sdDoubleHalo(pLo, 0.88 * haloScale, 0.062, 0.67 * haloScale, 0.036, 0.048, angLo);
    res = opMin(res, vec2(dLoHalo, 5.0));

    return res;
}

vec3 calcNormal(vec3 p, float tLoop, float openAmt) {
    const float h = 0.0016;
    const vec2 k = vec2(1.0, -1.0);
    vec3 n = k.xyy * mapScene(p + k.xyy * h, tLoop, openAmt).x
           + k.yyx * mapScene(p + k.yyx * h, tLoop, openAmt).x
           + k.yxy * mapScene(p + k.yxy * h, tLoop, openAmt).x
           + k.xxx * mapScene(p + k.xxx * h, tLoop, openAmt).x;
    return normalize(n + vec3(0.0, 1e-6, 0.0));
}

vec3 getKeyLightDir(int lightMode) {
    if (lightMode == 2) return normalize(vec3(-0.72, 0.65, 0.35));
    if (lightMode == 3) return normalize(vec3(0.15, 0.45, -0.88));
    return normalize(vec3(0.55, 0.78, 0.38)); // Hero Spider-Verse / Hades key
}

// ============================================================================
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 0.985);
}

// ============================================================================
float ph,t,op,power,impact,front;
const vec3 ember=vec3(1.,.254,.021),sun=vec3(1.,.61,.085),ivory=vec3(1.,.88,.52);
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float line(float d,float w,float aa){return 1.-smoothstep(w-aa,w+aa,abs(d));}
float az(vec2 p){return atan(p.y,p.x+1.e-7);}

vec3 pavement(vec3 p,vec3 rd){
    float r=length(p.xz),a=az(p.xz);
    float aa=.0025+.001*r*r;
    vec2 uv=rot2(.26)*p.xz;
    float stone=fbm2(uv*3.);
    float grain=vnoise2(uv*87.);
    float row=floor((r+.36)/1.12);
    float edge=(fract((r+.36)/1.12)-.5)*1.12;
    float seam=(fract(a*24./TAU+.5*mod(row,2.))-.5)*TAU/24.*r;
    float joint=min(.56-abs(edge),abs(seam));
    float tile=hash12(vec2(row,floor(a*24./TAU+.5*mod(row,2.))));
    vec3 base=vec3(.014,.019,.043)*(.48+stone+.32*tile+.11*grain);
    float shadow=smoothstep(.0,.38,sdOctagon(rot2(PI/8.)*p.xz,1.53));
    vec3 c=base+ember*(.062+.24*power)*exp(-1.7*max(0.,r-1.55))*(.35+stone);
    float spoke=abs(sin(a*8.));
    float inlay=max(line(abs(r-1.94)-.052,.009,aa),line(r-2.75,.016,aa));
    inlay=max(inlay,line(abs(r-2.29)+.71*spoke,.36,aa)-line(abs(r-2.29)+.71*spoke,.335,aa));
    inlay=max(inlay,line(r-2.07,.056,aa)*line(sin(96.*a),.28,aa*22.));
    float wave=(r-1.48-3.35*(ph*3.-1.01));
    float shock=bell(wave/.12)*(1.-smoothstep(2.,4.4,r));
    c+=sun*inlay*(.09+.25*power+shock)+ember*shock*.56;
    float refl=bell((p.x+.26*(stone-.45))/(.105+.17*r));
    c+=sun*refl*max(rd.z*-1.,0.)*smoothstep(.0,1.,p.z)*(.08+.54*power)*(.2+stone+grain*.32);
    c*=mix(.17,1.,smoothstep(.006,.018+aa,joint))*(.17+.83*shadow);
    return mix(c,vec3(.009,.008,.025),smoothstep(3.,8.,r));
}
vec3 gilt(vec3 p,vec3 n,vec3 rd,float id){
    float r=length(p.xz);
    if(id==3.)return mix(ember*.35,ivory*2.,exp(-r*r*3.))*(.57+power*1.6);
    bool upper=id==4.;
    float ang=id==2.?PI/8.:(upper?t*.25+PI/8.:-t*.25);
    vec2 q=abs(rot2(ang)*p.xz);
    q=vec2(max(q.x,q.y),min(q.x,q.y));
    vec2 g=abs(rot2(PI/4.)*q);
    if(g.y<q.y)q=g;
    float h=id==2.?.126:p.y-(upper?2.52+.045*sin(t)+.1*op:1.62+.04*sin(t+2.094)+.05*op);
    float R=id==2.?1.38:(upper?1.24:.88)*(1.+.055*op+.012*sin(t));
    float y=id==2.?p.y-.124:h;
    float rail=q.x-R;
    float diamond=.50*abs(rail-.021)+q.y;
    float top=smoothstep(.42,.82,n.y);
    float insert=mix(line(y,id==2.?.068:.030,.006),line(rail,id==2.?.073:.040,.006),top);
    if(id!=2. && diamond<.145)insert=0.;
    float lozenge=abs(rail)+abs(q.y-R*.205)*.48;
    float mark=line(lozenge,.035,.006)*top;
    float groove=line(abs(y)-(id==2.?.065:.027),.006,.004);
    vec3 L=getKeyLightDir(uLightMode);
    vec3 refl=reflect(rd,n);
    float inner=max(0.,dot(n,normalize(vec3(-p.x,.24,-p.z))));
    float key=dot(n,L);
    float stripe=dot(refl,L);
    float spec=bell((stripe-.88)/.093)+1.3*bell((stripe-.985)/.024);
    float rim=pow(clamp(1.+dot(n,rd),0.,1.),5.);
    float shade=.055+.13*smoothstep(-.38,-.22,key)+.49*smoothstep(.44,.52,key)+.10*top;
    // The high-contrast reflected arch and narrow bevel highlights follow each facet.
    vec3 axis=normalize(vec3(-p.x,0.,-p.z));
    float sky=dot(refl,normalize(vec3(-.58,.47,-.44)+axis*.46));
    float arch=.11+.23*smoothstep(-.64,-.55,sky)+.44*smoothstep(.23,.27,sky)
              +.48*bell((sky+.22)/.15)+.72*bell((sky-.59)/.09);
    float edge=4.*abs(n.y)*(1.-abs(n.y));
    float ao=clamp(mapScene(p+n*.117,t,op).x/.117,.0,1.);
    float glint=bell((dot(axis,refl)-.94)/.085);
    vec3 c=vec3(1.,.355,.036)*shade*arch+ivory*(spec*.62+rim*.35)
          +sun*inner*(.19+power*.75)+ivory*glint*(.18+power);
    c+=sun*edge*(.18+.8*arch);
    c*=.32+.68*ao;
    c*=.72+.28*smoothstep(-.09,.08,y);
    if(id==2. && rail<-.14){
        insert=top*max(line(q.x-.94,.058,.007),line(q.x-.56,.047,.007));
        mark=top*line(abs(q.x-.94)+abs(q.y)*.45,.049,.006);
    }
    c*=.54+.46*smoothstep(.025,.16,p.y);
    c=mix(c,vec3(.026,.009,.021)+ember*(.054*spec+.035*inner)+sun*groove*.52,insert*.96);
    c+=sun*(.56+power)*mark;
    if(id!=2. && diamond<.138){
        c*=.34+.66*smoothstep(.085,.098,diamond);
        c+=ivory*line(diamond,.048,.006)*(.64+power);
    }
    return mix(c,vec3(.006,.003,.011),.87*(1.-smoothstep(.035,.19,-dot(n,rd))));
}

// Evaluate the emission along the visible chord using a view-normal density sample.
// The downward front compresses the strands before striking the well.
vec3 shaft(vec3 c,vec3 ro,vec3 rd,float hit){
    float b=length(rd.xz);
    vec2 dir=rd.xz/b;
    float nearAxis=-dot(ro.xz,dir)/b;
    float x=dot(ro.xz,vec2(dir.y,-dir.x));
    float y=ro.y+rd.y*nearAxis;
    float vis=smoothstep(-.52,-.30,hit-nearAxis)*(1.-smoothstep(.91,1.35,abs(x)));
    float energy=.22+.78*power+.23*op;
    if(abs(x)<1.35 && vis>.0){
        float z=y*1.18+ph*TAU;
        float wave=bell((y-front)/.47);
        float width=.16+.146*power+.071*wave+.045*op+.12*impact*bell((y-.1)/.34);
        vec2 uv=vec2(x*9.,y*1.65)+vec2(.42*cos(z),sin(z));
        float flow=fbm2(uv+1.75*fbm2(uv*.59+vec2(sin(t),cos(t))));
        float dist=abs(x+.031*sin(z*1.9+.10*t)+.063*(flow-.48));
        float u=dist/width;
        float strand=fbm2(vec2(x*47.+flow*2.,y*2.3+1.7*sin(z)));
        float jacket=u+.48*(flow-.46)+.31*(strand-.5);
        float core=1.-smoothstep(.34,.40,jacket);
        float shell=1.-smoothstep(.72,.79,jacket);
        float chord=sqrt(max(0.,sq(width*1.3)-sq(dist)))/b;
        float path=clamp(hit-nearAxis+chord,0.,2.*chord);
        float density=(1.-smoothstep(.88,1.29,jacket))*(2.+strand*6.);
        float alpha=1.-exp(-density*path);
        vec3 fire=mix(ember*.84,sun*1.36,shell);
        fire=mix(fire,vec3(2.85,2.54,1.84),core);
        fire+=ivory*(line(jacket-.88,.026,.022)+smoothstep(.56,.69,strand))*.72;
        c=mix(c,fire*(.65+.47*energy+wave*.47),vis*alpha);
        c+=vis*energy*(ember*.49*exp(-3.7*dist)+sun*wave*.56*bell(x/.6));
        for(int i=0;i<6;i++){
            float k=float(i),side=mod(k,2.)*2.-1.;
            float a=z+k*5.;
            float d=x-side*(width+.055+.047*k+.074*sin(a)+.049*sin(3.*a+k)+.065*(flow-.5));
            c+=vis*sun*(line(d,.006+.008*sq(cos(a)),.005)+.24*bell(d/.042))*smoothstep(-.43,.8,cos(a*.5+.5*t))*energy;
        }
    }
    return c;
}
vec3 flare(vec2 p,float s){
    p=abs(p)/s;
    float r=length(p);
    return sun*.52*exp(-4.*r)+ivory*(1.-smoothstep(.73,1.,r+31.*p.x*p.y));
}
vec3 sparks(vec3 ro,vec3 rd,float hit){
    vec3 c=vec3(0.);
    for(int i=0;i<54;i++){
        float k=float(i);
        vec3 seed=vec3(hash12(vec2(k,13)),hash12(vec2(k,32)),hash12(vec2(k,1)));
        float life=fract(ph-.313-.34*seed.z*seed.z);
        float a=TAU*seed.x;
        // Keep the spray under the first halo. The outer sparks lift off
        // from the moving pavement wave, beyond both rotating crowns.
        bool outer=i>=36;
        if(outer)life=fract(ph-.37-.17*seed.z);
        float r=outer?1.815+1.7085*seed.z+life*.26:.24+life*(1.44+1.69*seed.y);
        float y=outer?.04+life*(4.25+2.85*seed.y)-5.1*life*life:.34+life*(3.21+seed.z*.99)-4.7*life*life;
        vec3 p=vec3(r*cos(a),y,r*sin(a));
        float depth=dot(p-ro,rd);
        if(depth>hit+.09 || y<.18)continue;
        vec3 d=ro+rd*depth-p;
        if(dot(d,d)>.12)continue;
        float gain=smoothstep(-.09,.06,hit-depth)*smoothstep(.016,.088,life)*(1.-smoothstep(.40,.69,life))*smoothstep(.18,.45,y);
        float size=.027+.102*seed.y*seed.y*seed.y;
        gain*=1.-smoothstep(.50,.63,life);
        c+=gain*flare(vec2(dot(d,normalize(vec3(-rd.z,0.,rd.x))),d.y*.68),size);
    }
    return c;
}
vec3 render(vec2 uv){
    vec3 ro=vec3(0.,3.99,7.24),target=vec3(0.,1.30,0.);
    if(uCamMode==1){ro=vec3(1.8,3.74,2.64);target=vec3(.33,2.20,0.);}
    vec3 w=normalize(target-ro),u=normalize(cross(w,vec3(0,1,0))),v=cross(u,w);
    vec3 rd=normalize(w*1.64+uv.x*u+uv.y*v);
    float floorT=ro.y/max(.0001,-rd.y);
    float hit=floorT,id=1.;
    float travel=max(.001,length(ro.xz)-1.85),ink=1.;
    for(int i=0;i<125;i++){
        vec3 p=ro+rd*travel;
        vec2 info=mapScene(p,t,op);
        if(info.x<.00058){id=info.y;hit=travel;break;}
        ink=min(ink,info.x/travel);
        travel+=info.x*.94;
        if(travel>floorT || p.z< -1.86)break;
    }
    vec3 p=ro+rd*hit;
    vec3 c;
    if(id==1.)c=pavement(p,rd);
    else c=gilt(p,calcNormal(p,t,op),rd,id);
    if(id==1.)c*=mix(.24,1.,smoothstep(.0006,.002,ink));
    if(uLightMode!=1){
        c=shaft(c,ro,rd,hit);
        float y=2.52+.045*sin(t)+.10*op;
        vec3 rel=vec3(0,y,0)-ro;
        vec2 d=uv*dot(rel,w)/1.64-vec2(dot(rel,u),dot(rel,v));
        float flash=.24+.49*power+.47*bell((front-y)/.52);
        c+=flash*(flare(d*vec2(.46,1.45),.63)+flare(rot2(PI*.25)*d,.59)*.72+ember*.31*bell(length(d)/.72));
        c+=sparks(ro,rd,hit);
    }
    c*=1.-.37*dot(uv,uv);
    if(uLightMode==1)c=vec3(.014+dot(c,vec3(.30,.59,.11))*.7);
    return pow(acesToneMap(max(c,vec3(.003))),vec3(1./2.2));
}
void main(){
    ph=fract(uTime/3.);
    t=TAU*ph;
    op=clamp(uOpen,0.,1.);
    float sec=3.*ph;
    power=smoothstep(.31,1.04,sec)*(1.-smoothstep(1.31,2.76,sec));
    front= .12+(1.02-sec)*7.;
    impact=bell((sec-1.12)/.28);
    vec2 res=max(uResolution,vec2(1));
    vec2 uv=(gl_FragCoord.xy-.5*res)/res.y;
    vec2 delta=vec2(.249,.187)/res.y;
    fragColor=vec4(.5*(render(uv+delta)+render(uv-delta)),1.);
}

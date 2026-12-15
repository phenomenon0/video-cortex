#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// =============================================================================
// 05_arcane_homing_orb_trail.glsl
// Levitating high-velocity arcane homing energy orb streaking above a dark wet
// tiled obsidian arena floor: incandescent white-cyan swirling core enclosed by
// two counter-rotating tilted golden-cyan gyroscopic orbital rings, trailing a
// curved luminous cobalt-cyan volumetric comet tail laced with spiraling golden
// stardust sparks and casting a vivid gliding pool of cyan & gold light.
// =============================================================================

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Unified Arcane Palette (Locked)
const vec3 COL_FLOOR  = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN   = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD   = vec3(1.00, 0.68, 0.18);
const vec3 COL_CORE   = vec3(1.00, 0.96, 0.86);

// -----------------------------------------------------------------------------
// Math & Procedural Noise Utilities
// -----------------------------------------------------------------------------
mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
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
        p = m * p * 2.04 + vec2(13.7, 7.1);
        a *= 0.5;
    }
    return v;
}

// Original study credits incl. moodboard: credit.md#shader-vfx_palette-lib-05-arcane-homing-orb-trail
// Hash: David Hoskins. Distance and tetrahedral normal methods: Inigo Quilez.
// Filmic fit: Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
float phase,a,px,charge;
mat3 A,B,C;
const float S=.49,H=.871722;
const vec3 blue=vec3(.009,.087,.81),ice=vec3(.035,.645,1.),amber=vec3(1.,.39,.055);
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float height(float t){return .861+.126*sin(t-1.1)+.066*sin(2.*t+.6);}
float steer(float t){return .32*cos(t-.1);}
// Orthonormal camera coordinates. The camera follows the mean velocity.
// x is lag along the flight axis, t is the corresponding emission time.
vec3 path(float x){
    float t=a-x*TAU/4.8;
    float z=-.75*x+steer(t);
    return vec3(x,H*height(t)-S*z,S*height(t)+H*z);
}
mat3 plane(float angle,float tilt){
    vec3 x=vec3(cos(angle),sin(angle),0);
    vec3 y=vec3(-x.y*cos(tilt),x.x*cos(tilt),sin(tilt));
    return transpose(mat3(x,y,cross(x,y)));
}
float band(vec3 q,float r,vec2 size){
    vec2 b=abs(vec2(length(q.xy)-r,q.z))-size+.005;
    return length(max(b,0.))+min(max(b.x,b.y),0.)-.005;
}
vec2 model(vec3 p){
    float d=length(p)-.248;
    float i=band(A*p,.614,vec2(.021,.043));
    float j=band(B*p,.477,vec2(.017,.033));
    float k=band(C*p,.348,vec2(.009,.013));
    vec2 h=i<j?vec2(i,1):vec2(j,2);
    if(k<h.x)h=vec2(k,3);
    return d<h.x?vec2(d,0):h;
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    const float e=.00065;
    return normalize(k.xyy*model(p+k.xyy*e).x+k.yyx*model(p+k.yyx*e).x+
                     k.yxy*model(p+k.yxy*e).x+k.xxx*model(p+k.xxx*e).x);
}
vec3 key;
vec3 shade(vec3 p,float id){
    vec3 n=normalAt(p);
    float diffuse=max(0.,dot(n,key));
    vec3 r=reflect(vec3(0,0,-1),n);
    float glint=bell((1.-dot(r,key))/.12);
    if(uLightMode==1)return vec3(.064+.32*diffuse+.12*glint+.05*n.z);
    if(id==0.){
        float depth=max(0.,1.-dot(p.xy,p.xy)/sq(.248));
        vec2 u=rot2(a+2.45*depth)*p.xy/.248;
        float w=fbm2(2.5*u+1.5*depth);
        float f=fbm2(4.6*u+vec2(w,-w)*3.1);
        float thread=bell((f-.49)/.042)+.54*bell((f-.34)/.025);
        thread*=smoothstep(.06,.46,depth);
        return charge*(blue*.19+ice*(.018+.51*sq(f)+.83*thread)+
            vec3(.6,1.,1.2)*(1.8*bell(length(u)*3.3)+.52*thread*thread+
            .75*bell(n.z*5.)));
    }
    vec3 q=id==1.?A*p:id==2.?B*p:C*p;
    float width=id==1.?.043:id==2.?.033:.013;
    float v=q.z/width;
    float theta=atan(q.y,q.x)+(id==2.?a:-a);
    float sector=abs(fract(theta*6./TAU+.5)-.5);
    float notch=abs(fract(theta*60./TAU+.5)-.5);
    float ticks=(1.-smoothstep(.06,.19,notch))*smoothstep(.22,.56,abs(v));
    float lozenge=abs(sector*11.+abs(v)-.73);
    float inlay=max(bell(lozenge*8.),bell(v*6.)*smoothstep(.07,.1,sector));
    float hot=bell((1.-cos(3.*theta))/.22);
    float rim=bell((abs(v)-.78)*11.);
    vec3 gold=vec3(.88,.39,.083);
    vec3 metal=gold*(.036+.29*diffuse+1.4*glint+.48*bell((r.y-.14)*5.)+.16*rim);
    metal+=vec3(.27,.55,.65)*smoothstep(.51,.96,dot(r,-normalize(p)));
    metal+=gold*.74*bell((r.x+.47)*8.)+vec3(.07,.19,.32)*bell((r.y+.6)*6.);
    metal*=1.-.53*ticks;
    return metal+charge*(id==3.?ice*.28:amber*(.038+.24*hot+.41*rim)+
                     mix(amber,ice,id==2.?.78:.06)*inlay*(.52+1.7*hot));
}
// Wet obsidian, tile-local grain, pooled specular return from the moving source.
vec3 arena(vec2 uv){
    float z=-uv.y/S;
    vec2 coord=rot2(-.6435011)*vec2(uv.x,z)-vec2(6.*phase,0)+vec2(.27,.38);
    vec2 cell=mod(floor(coord),6.);
    vec2 local=fract(coord);
    float id=hash12(cell);
    vec2 edge=min(local,1.-local);
    float d=min(edge.x,edge.y);
    vec2 st=local+id*37.;
    float m=fbm2(st*5.);
    float vein=bell((fbm2(st*9.+m*3.)-.44)*21.);
    float grain=vnoise2(st*55.);
    float wet=smoothstep(.29,.61,m+.075*grain);
    float tile=smoothstep(.002,.011,d);
    float lip=bell((d-.014-.004*grain)/(.003+px));
    vec2 delta=vec2(uv.x,z-steer(a));
    float pool=1./(.51+dot(delta,delta));
    float fac=(.21+.81*m+.32*grain+.16*vein)*(.4+.6*tile);
    vec3 bg=vec3(.004,.006,.016);
    vec3 lit=vec3(.008,.018,.041)*(.32+id)+vec3(.005,.047,.085)*pool*charge;
    if(uLightMode==3)lit+=blue*.036;
    if(uLightMode==2)lit+=amber*.022;
    vec2 mirrorPos=uv-vec2(0.,-H*height(a)-S*steer(a));
    mirrorPos+=vec2(m-.5,grain-.5)*(.18-.12*wet);
    float dist=length(mirrorPos);
    vec3 refl=ice*(.54*bell(dist/.255)+.16*bell(dist/.53));
    vec3 ray=vec3(0.,-2.*S*H,1.-2.*S*S);
    vec3 offset=vec3(mirrorPos.x,mirrorPos.y*ray.z,-mirrorPos.y*ray.y);
    for(int i=0;i<2;i++){
        mat3 M=i==0?A:B;
        vec3 u=M*offset,v=M*ray;
        vec3 pt=u-v*u.z/(sign(v.z+1e-6)*max(abs(v.z),.02)+1e-7);
        refl+=amber*.23*bell((length(pt)-(i==0?.614:.477))/.045)*smoothstep(.02,.17,abs(v.z));
    }
    lit+=blue*.033*bell((delta.y+.75*delta.x)/.75)*bell((delta.x-1.)/.95);
    lit=lit*fac+lip*(.026+.094*pool)*mix(amber,ice,edge.x<edge.y?.92:.32)*(.2+grain);
    lit+=charge*refl*tile*(.12+.88*wet);
    if(uLightMode==1)lit=vec3(.085*fac*(1.-.37*pool)+.044*lip);
    return mix(bg,lit,1.-smoothstep(.1,2.9,-z));
}
vec3 wake(vec2 uv,float hit){
    float x=uv.x;
    float s=clamp(x/2.37,0.,1.);
    vec3 axis=path(x);
    float y=uv.y-axis.y;
    float env=smoothstep(.025,.25,x)*(1.-smoothstep(.58,1.,s));
    if(env<=0.||abs(y)>.86)return vec3(0.);
    float theta=a-TAU*x/4.8;
    vec2 coord=vec2(cos(theta),sin(theta))*3.7;
    float roll=fbm2(coord+normalize(coord)*y*4.7)-.48;
    float width=(.19-.10*s)*charge;
    float off=y+roll*.146;
    float f=fbm2(coord*1.9+normalize(coord)*off*10.+vec2(roll,roll));
    float curl=off+.097*(f-.5);
    float tau=bell(curl/width)*(.26+f*f*2.);
    float trans=exp(-tau);
    vec3 col=blue*(.072*bell(y/.33)+1.-trans)*(.4+.9*f)+ice*.4*bell(curl/(.052+.02*f));
    for(int i=0;i<7;i++){
        float j=float(i);
        float phi=theta*(3.+mod(j,3.))+j*2.39+roll*1.6;
        float rad=(.044+.033*j)*(1.-.64*s);
        float dy=curl+sin(phi)*rad;
        float z=axis.z+rad*cos(phi);
        float vis=smoothstep(hit-.028,hit+.028,z);
        float t=.004+.008*sq(sin(j*3.7+theta*4.));
        vec3 tint=i==5?amber:mix(ice,blue,j*.13);
        col+=tint*(.6*bell(dy/t)+.118*bell(dy/(t*4.)))*vis*(.24+f)*(.65+.35*cos(phi));
    }
    return col*env*charge*smoothstep(hit-.20,hit+.20,axis.z);
}
vec3 sparks(vec2 uv,float hit){
    vec3 light=vec3(0);
    for(int i=0;i<94;i++){
        float j=float(i);
        float s=fract(phase*2.+hash12(vec2(j,3.)));
        float x=2.4*s;
        if(abs(uv.x-x)>.105)continue;
        float rand=hash12(vec2(1,j));
        float r=(.07+.34*rand)*(1.-.35*s);
        float ang=j*2.4+s*6.;
        vec3 p=path(x)+vec3(0,r*cos(ang)-.16*s*s,r*sin(ang));
        vec2 d=uv-p.xy;
        d.y-=d.x*(.37-r*sin(ang)*2.5);
        float size=.0019+.0046*sq(rand)+px*.32;
        float l=length(d*vec2(.39,1.))/size;
        float energy=smoothstep(.055,.18,s)*(1.-smoothstep(.61,.97,s))*smoothstep(hit-.012,hit+.012,p.z);
        light+=energy*(amber*(1.5*bell(l)+.11*bell(.30*l))+COL_CORE*.75*bell(l*1.7));
    }
    return light;
}
vec3 render(vec2 uv){
    vec3 center=path(0.);
    vec2 d=uv-center.xy;
    float radius=length(d);
    float hit=-10.;
    vec3 color=arena(uv);
    if(radius<.65){
        float z=sqrt(max(.65*.65-radius*radius,0.));
        for(int i=0;i<104;i++){
            vec3 p=vec3(d,z);
            vec2 h=model(p);
            if(h.x<.00032){hit=z+center.z;color=shade(p,h.y);break;}
            z-=h.x*.93;
            if(z<-.65)break;
        }
    }
    vec3 fx=wake(uv,hit)+sparks(uv,hit);
    // Project each bright inlay directly, so its halo crosses the silhouette smoothly.
    for(int i=0;i<6;i++){
        float ang=TAU*float(i)/3.+(i<3?a:-a);
        vec3 spot=transpose(i<3?A:B)*vec3(cos(ang),sin(ang),0.)*(i<3?.614:.477);
        vec2 v=d-spot.xy;
        float l=length(v);
        float flare=bell(v.y/.007)*bell(v.x/.085);
        fx+=amber*charge*(.18*bell(l/.078)+.58*bell(l/.023)+.19*flare)
            *smoothstep(hit-.10,hit+.01,center.z+spot.z);
    }
    float halo=bell(radius/.39);
    fx+=charge*(blue*.17*halo+ice*(.19*bell((radius-.245)/.045)+.042*bell(radius/.65)))
        *smoothstep(hit-.15,hit+.15,center.z);
    if(uLightMode==1)return vec3(dot(color+.042*fx,vec3(.2126,.7152,.0722)));
    return color+fx;
}
void main(){
    phase=fract(uTime/3.);a=TAU*phase-1.63;
    charge=1.+.36*clamp(uOpen,0.,1.);
    key=normalize(uLightMode==2?vec3(1,.12,.09):uLightMode==3?vec3(.23,.45,-1):vec3(-.52,.81,.47));
    A=plane(.48+.34*sin(a),1.02+.24*cos(a));
    B=plane(-.72+.35*cos(a),-1.08+.23*sin(a));
    C=plane(1.2+a,.72+.31*sin(2.*a));
    bool macro=uCamMode==1;
    px=max(3.52/uResolution.x,2.64/uResolution.y)*(macro?.47:1.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px+(macro?path(0.).xy:vec2(.725,.89));
    vec2 e=px*vec2(.21,-.28);
    vec3 c=.5*(render(uv-e)+render(uv+e));
    c=max(c,vec3(.002));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(.454545)),1.);
}

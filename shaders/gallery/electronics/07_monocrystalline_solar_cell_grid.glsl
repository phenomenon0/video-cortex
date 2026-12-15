#version 300 es
// electronics-lib-07-monocrystalline-solar-cell-grid | see credit.md
// D. Hoskins hash, I. Quilez box distances, K. Narkowicz filmic curve.
// See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Material IDs
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;
const float TILE_TILT = 0.44; // ~25.2 deg resting angle on studio bench
const float COS_TILT = 0.904751663;
const float SIN_TILT = 0.425939465;

const vec3 FRAME_HALF = vec3(0.82, 0.045, 0.82);
const float FRAME_RAD = 0.010;
// Exact vertical center so the tilted frame's bottom-front bevel kisses y = 0.0
const float TILE_Y_CENTER =
    (FRAME_HALF.y - FRAME_RAD) * COS_TILT +
    (FRAME_HALF.z - FRAME_RAD) * SIN_TILT +
    FRAME_RAD;

// Hash & Procedural Noise / Voronoi
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * valueNoise(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Two-pass Voronoi returning:
// xy = winning cell ID, z = distance to nearest grain boundary, w = cell hash
vec4 voronoiCrystal(vec2 x) {
    vec2 n = floor(x);
    vec2 f = fract(x);

    vec2 mg, mr;
    vec2 bestCell = vec2(0.0);
    float md = 8.0;

    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            // Slight irregularity for natural polycrystalline silicon ingots
            vec2 r = g + (0.12 + 0.76 * o) - f;
            float d = dot(r, r);
            if (d < md) {
                md = d;
                mr = r;
                mg = g;
                bestCell = n + g;
            }
        }
    }

    // Distance to nearest border edge
    md = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = mg + vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + (0.12 + 0.76 * o) - f;
            if (dot(mr - r, mr - r) > 0.00001) {
                md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
            }
        }
    }

    return vec4(bestCell, md, hash12(bestCell));
}

// -----------------------------------------------------------------------------
// SDF Primitives & Coordinate Transforms
// -----------------------------------------------------------------------------
vec3 worldToTile(vec3 p) {
    vec3 w = p - vec3(0.0, TILE_Y_CENTER, 0.0);
    return vec3(
        w.x,
        w.y * COS_TILT + w.z * SIN_TILT,
       -w.y * SIN_TILT + w.z * COS_TILT
    );
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - (b - r);
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// Tile frame and wedge share the q.y = -.045 mating plane.
vec3 localDir(vec3 d){
    return vec3(d.x,d.y*COS_TILT+d.z*SIN_TILT,d.z*COS_TILT-d.y*SIN_TILT);
}
float span(vec2 p){return max(abs(p.x),abs(p.y));}
float sq(float x){return x*x;}
float assembly(vec3 p){
    vec3 q=worldToTile(p);
    float r=span(q.xz);
    float body=sdRoundBox(q,FRAME_HALF,FRAME_RAD);
    float rebate=max(.762-r+.8*max(0.,q.y-.031),.024-q.y);
    body=max(body,-rebate*.78);
    body=max(body,min(.816-r,.006-abs(q.y+.007)));
    float stand=sdRoundBox(p-vec3(0,.34,-.39),vec3(.55,.34,.094),.012);
    return min(body,max(stand,q.y+.045));
}
vec3 normalAt(vec3 p){
    vec2 h=vec2(.00024,0);
    return normalize(vec3(assembly(p+h.xyy)-assembly(p-h.xyy),
                          assembly(p+h.yxy)-assembly(p-h.yxy),
                          assembly(p+h.yyx)-assembly(p-h.yyx)));
}
float shadow(vec3 p,vec3 l){
    float t=.002, s=1.;
    for(int k=0;k<40;k++){
        float d=assembly(p+l*t);
        s=min(s,4.3*d/t);
        if(d<.00015||t>3.2)break;
        t+=max(.001,d);
    }
    return smoothstep(0.,1.,s);
}
// Finite strip reflected in the sample coordinate system.
float strip(vec2 p,vec3 r,float blur){
    vec2 uv=p+1.65*r.xz/max(.1,r.y);
    float x=uv.x-.39*uv.y+.56;
    if(uLightMode==2)x+=.85;
    if(uLightMode==3)x-=.76;
    float w=.123+blur;
    return (exp(-sq(x/w))+.41*exp(-sq((x-.41)/(.029+blur*.68))))
         *exp(-sq((uv.y+1.48)/1.95))*smoothstep(.05,.35,r.y);
}
vec3 reflection(vec2 p,vec3 r,float blur){
    vec3 c=vec3(.043,.056,.079)+vec3(.15,.17,.19)*smoothstep(-.4,.8,r.y);
    c+=vec3(2.1,2.34,2.65)*strip(p,r,blur);
    c+=vec3(1.7,1.57,1.32)*exp(-sq((r.z+.19*p.y-.44)/(.08+blur)));
    c+=vec3(.83,.92,1.1)*exp(-sq((r.x+.15*p.x-.79)/(.08+blur)));
    return c;
}
// Integrated coverage of a periodic screen print over the pixel footprint.
float integral(float x,float duty){
    x+=.5*duty;
    return floor(x)*duty+min(fract(x),duty);
}
float grid(float z,float footprint){
    float x=z/.020, h=.62*footprint/.020;
    float a=(integral(x+h,.044)-integral(x-h,.044))/(2.*h);
    float b=(integral(x+1.65*h,.044)-integral(x-1.65*h,.044))/(3.3*h);
    return clamp(.65*a+.35*b,0.,1.);
}
vec3 cell(vec2 p,vec3 eye,vec3 light,float px){
    vec2 a=abs(p);
    float edge=max(span(p)-.741,length(p)-.918);
    float wall=.762-span(p);
    float lightLevel=.38+.67*max(0.,light.y);
    float shade=.46+.54*smoothstep(.0,.023,wall);
    // Light reaching the inset laminate over the lip of the frame.
    vec2 entry=p+.021*light.xz/max(.13,light.y);
    shade*=.63+.37*smoothstep(-.019,.019,.7732-span(entry));
    vec3 base=vec3(.62,.63,.61)*lightLevel*shade;
    base*=1.-.48*exp(-abs(edge)/.004);
    base*=.92+.12*valueNoise(p*246.)+.06*valueNoise(p*54.);
    if(wall<.006)base=vec3(.018,.023,.028)*shade;
    vec3 r=vec3(-eye.x,eye.y,-eye.z);
    float grain=fbm2(p*9.)-.45;
    float mic=(valueNoise(p*362.)-.5)*(1.-smoothstep(.002,.006,px));
    float poly=clamp(uOpen,0.,1.);
    vec3 film=vec3(.006,.016,.055);
    vec3 rs=r;
    if(poly>0.){
        vec4 domain=voronoiCrystal(p*5.3+3.);
        vec2 tilt=hash22(domain.xy+7.)-.5;
        float twins=smoothstep(.1,.17,sin(dot(p,tilt)*144.))*step(.6,domain.w);
        rs=normalize(r+poly*vec3(tilt.x,.03,tilt.y)*(.69+.25*twins));
        film=mix(film,mix(vec3(.004,.013,.06),vec3(.035,.105,.32),domain.w)*(.9+.25*twins),poly);
    }
    float shine=strip(p,rs,.29);
    float fres=pow(clamp(1.-eye.y,0.,1.),5.);
    vec3 si=film*lightLevel*(.78+.42*grain+.17*mic);
    si+=vec3(.013,.044,.158)*shine*(.94+.32*grain+.23*mic);
    si+=vec3(.004,.008,.023)*exp(-sq((rs.x+.31*p.x+.1)/.42));
    si*=.75+.25*smoothstep(0.,.004,-edge);
    float silver=grid(p.y,px)*(1.-smoothstep(-.011-px,-.011+px,edge));
    vec3 ag=vec3(.40,.43,.48)*(.76+shine*.87+.26*mic)*lightLevel;
    float x=p.x-clamp(round(p.x/.45),-1.,1.)*.45;
    float end=abs(p.y)-.716;
    float ribbon=max(abs(x)-.009,end);
    // Flared screen-printed solder lands at twelve-finger intervals.
    float land=abs(mod(p.y+.12,.24)-.12);
    float flare=1.-smoothstep(.014,.029,land);
    float pad=max(abs(x)-.0104-.0046*flare,end-.008);
    float wet=valueNoise(p*vec2(560,42))-.5;
    float slope=.17*x/.009+.096*wet+.48*sign(x)*smoothstep(.0068,.009,abs(x));
    vec3 tin=reflect(-eye,normalize(vec3(slope,1.,wet*.096+.045*flare)));
    vec3 metal=reflection(p,tin,.104)*vec3(.82,.78,.74)*(.82+.33*wet)+.061;
    si=mix(si,ag,silver);
    si*=1.-.47*exp(-abs(pad)/.0017);
    si=mix(si,ag*(.65+.51*flare),1.-smoothstep(-px*.5,px*.5,pad));
    metal+=.23*flare*exp(-sq((abs(x)-.006)/.002));
    si=mix(si,metal,1.-smoothstep(-px*.5,px*.5,ribbon));
    vec3 laminate=mix(si,base,smoothstep(-.52*px,.52*px,edge))*shade;
    return laminate+(.029+.88*fres)*reflection(p,r,.061)*shade;
}
vec3 sampleScene(vec3 ro,vec3 rd,float cone){
    vec3 light=normalize(vec3(-.72,1.,.34));
    if(uLightMode==2)light=normalize(vec3(-1.,.24,.13));
    if(uLightMode==3)light=normalize(vec3(.24,.66,-1.));
    if(uLightMode==1)light=normalize(vec3(-.2,1.,.6));
    float floorT=-ro.y/rd.y;
    vec3 o=worldToTile(ro), d=localDir(rd);
    float t=(.024-o.y)/d.y;
    vec2 uv=o.xz+t*d.xz;
    if(span(uv)<.762 && span(uv+.021*d.xz/d.y)<.762){
        return cell(uv,-d,localDir(light),cone*t*sqrt(1.+sq(d.z/d.y)));
    }
    t=(.045-o.y)/d.y;
    for(int k=0;k<100;k++){
        float h=assembly(ro+t*rd);
        if(h<.000065||t>=floorT)break;
        t+=h*.96;
    }
    if(t>=floorT || assembly(ro+t*rd)>.00012){
        vec3 p=ro+rd*floorT;
        float occ=smoothstep(0.,.24,assembly(p));
        float key=shadow(p,light);
        float pool=exp(-.47*dot(p.xz+vec2(.92,.35),p.xz+vec2(.92,.35)));
        float grit=.83+.21*fbm2(p.xz*6.)+.15*valueNoise(p.xz*226.);
        return vec3(.123,.137,.153)*(.31+pool)*(.23+.77*key)*(.32+.68*occ)*grit;
    }
    vec3 p=ro+t*rd,q=worldToTile(p),n=localDir(normalAt(p));
    if(q.y<-.0451)return vec3(.016,.020,.026)*(.55+.45*shadow(p+.002*normalAt(p),light));
    if(span(q.xz)<.762 && q.y<.0242)return cell(uv,-d,localDir(light),cone*t);
    bool side=abs(q.x)>abs(q.z);
    float along=side?q.z:q.x;
    float across=side?q.x:q.z;
    float brush=valueNoise(vec2(along*19.,(across+q.y)*510.))-.5;
    vec3 r=reflect(d,n);
    brush+=.57*(valueNoise(vec2(along*11.,(across+q.y)*930.))-.5);
    float miter=abs(abs(q.x)-abs(q.z));
    float top=smoothstep(.73,.98,n.y);
    float seam=1.-.79*top*(1.-smoothstep(.0005,.0008+cone*t,miter));
    float polish=smoothstep(.12,.31,abs(n.y))*(1.-smoothstep(.85,.99,abs(n.y)));
    vec3 alloy=mix(vec3(.21,.24,.28),vec3(.76,.79,.8),polish);
    vec3 c=alloy*(reflection(q.xz,r,.14)+.18*max(dot(n,localDir(light)),0.));
    c*=seam*(1.+.31*brush)*(.31+.69*smoothstep(.0,.013,p.y));
    float radius=span(q.xz);
    c*=.32+.68*smoothstep(.764,.772,radius);
    c+=vec3(.41,.45,.48)*exp(-sq((radius-.775)/.00145))*seam*top;
    c*=1.-.52*exp(-sq((radius-.779)/.0017))*top;
    if(abs(q.y+.007)<.0065)c*=.26;
    return c;
}
void main(){
    float phase=2.*PI*fract(uTime/3.);
    float yaw=.44+.235*sin(phase), el=.54+.106*cos(phase);
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(.436,.616,-.386):vec3(0,.287,.052);
    vec3 eye=vec3(sin(yaw)*cos(el),sin(el),cos(yaw)*cos(el));
    vec3 ro=target+eye*(macro?1.69:4.5);
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    float cone=1./max(uResolution.y*(macro?2.35:2.04),uResolution.x*(macro?1.76:1.53));
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2)-.5,float(i/2)-.5);
        vec2 uv=(gl_FragCoord.xy-.5*uResolution+mat2(.5,.25,-.25,.5)*offset)*cone;
        vec3 c=sampleScene(ro,normalize(right*uv.x+up*uv.y-eye),cone);
        if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
        sum+=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    }
    fragColor=vec4(sum*.25,1.);
}

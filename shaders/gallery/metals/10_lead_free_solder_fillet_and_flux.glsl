#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;


// Lead-free solder fillet and flux | SAC305, tinned copper, ENIG
// David Hoskins hash, Inigo Quilez distance functions and tetrahedral
// normals, Krzysztof Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#metals
const float TAU=6.28318530718;
float cold,px;
vec3 key;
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

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);

    float n000 = hash12(i.xy + vec2(i.z * 17.0, i.z * 31.0));
    float n100 = hash12(i.xy + vec2(1.0 + i.z * 17.0, i.z * 31.0));
    float n010 = hash12(i.xy + vec2(i.z * 17.0, 1.0 + i.z * 31.0));
    float n110 = hash12(i.xy + vec2(1.0 + i.z * 17.0, 1.0 + i.z * 31.0));

    float z1 = i.z + 1.0;
    float n001 = hash12(i.xy + vec2(z1 * 17.0, z1 * 31.0));
    float n101 = hash12(i.xy + vec2(1.0 + z1 * 17.0, z1 * 31.0));
    float n011 = hash12(i.xy + vec2(z1 * 17.0, 1.0 + z1 * 31.0));
    float n111 = hash12(i.xy + vec2(1.0 + z1 * 17.0, 1.0 + z1 * 31.0));

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);

    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = m * p * 2.04 + vec2(13.1, 7.7);
        a *= 0.5;
    }
    return v;
}

float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

#define seg sdSegment2D
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float inside(float d){return 1.-smoothstep(-px,px,d);}
const vec2 A=vec2(-.82,-.28), B=vec2(.765,.265);
float via(vec2 q){return min(length(q-A),length(q-B));}
float routes(vec2 q){
    float d=min(seg(q,vec2(0),vec2(.55,0)),seg(q,vec2(.55,0),vec2(.98,-.43)));
    d=min(d,seg(q,vec2(.98,-.43),vec2(4,-.43)));
    d=min(d,seg(q,vec2(0),vec2(-.28,-.28)));
    d=min(d,seg(q,vec2(-.28),A));
    d=min(d,seg(q,B,vec2(.765,.51)));
    d=min(d,seg(q,vec2(.765,.51),vec2(.53,.745)));
    d=min(d,seg(q,vec2(.53,.745),vec2(-4,.745)));
    d=min(d,seg(q,vec2(-4,.875),vec2(.58,.875)));
    d=min(d,seg(q,vec2(.58,.875),vec2(1.14,.315)));
    d=min(d,seg(q,vec2(1.14,.315),vec2(4,.315)));
    vec2 w=q; w.y=-w.y;
    float bus=min(seg(w,vec2(-4,.62),vec2(-.5,.62)),seg(w,vec2(-.5,.62),vec2(-.28,.84)));
    bus=min(bus,seg(w,vec2(-.28,.84),vec2(4,.84)));
    return min(min(d-.041,bus-.054),min(via(q)-.112,length(q)-.46));
}
float legend(vec2 q){
    vec2 w=q-vec2(-.892,.077);
    float d=seg(w,vec2(0),vec2(0,.192));
    d=min(d,seg(w,vec2(0),vec2(.065,0)));
    d=min(d,seg(w,vec2(0,.104),vec2(.065,.104)));
    if(w.x>.065)d=min(d,abs(length(w-vec2(.065,.052))-.052));
    d=min(d,seg(w,vec2(.204,0),vec2(.204,.192)));
    d=min(d,seg(w,vec2(.204,0),vec2(.16,.042)));
    d=min(d,seg(w,vec2(.16,.192),vec2(.248,.192)));
    d=min(d,seg(q,vec2(-.995,-.44),vec2(-.995,.452)));
    d=min(d,seg(q,vec2(-.995,.452),vec2(-.56,.452)));
    d=min(d,seg(q,vec2(-.995,-.44),vec2(-.56,-.44)));
    return min(d-.014,length(q-vec2(-.563,.345))-.033);
}
// Signed field for the lead and capillary bridge. Datum is the land surface.
vec2 joint(vec3 p){
    float r=length(p.xz);
    float cut=p.y-.737+.14*p.x+.22*abs(p.z+.24*p.x);
    vec2 edge=vec2(r-.125,cut*.95)+.008;
    float pin=length(max(edge,0.))+min(max(edge.x,edge.y),0.)-.008;
    float a=atan(p.z,p.x+1e-8);
    float k=.030+.0018*sin(3.*a+.56)+.0012*sin(5.*a+9.*p.y)+.001*cos(a-.8);
    vec2 h=vec2(r-.053,p.y+.091);
    float wet=(h.x*h.y-k)/max(length(h),.06);
    float ball=length(vec2(r-.127,(p.y-.145)*.88))-.177-.012*sin(a*3.+p.y*7.);
    // End the bridge inside the wire, below the cut. The buried
    // portion fills the .153 radius plated opening around the lead.
    float solder=max(mix(max(wet,p.y-.435),ball,cold),-p.y-.002);
    solder=min(solder,max(r-.153,p.y));
    float blend=sat(.5+.5*(pin-solder)/.006);
    return vec2(mix(pin,solder,blend)-.006*blend*(1.-blend),blend);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float e=.00032;
    return normalize(k.xyy*joint(p+k.xyy*e).x+k.yyx*joint(p+k.yyx*e).x+
                     k.yxy*joint(p+k.yxy*e).x+k.xxx*joint(p+k.xxx*e).x);
}
float visibility(vec3 p){
    float t=.012,s=1.;
    for(int i=0;i<30;i++){
        vec3 q=p+t*key;
        float d=joint(q).x;
        s=min(s,max(smoothstep(.72,.87,q.y),5.*d/t));
        if(s<.001||q.y>.87||t>2.)break;
        t+=max(d,.009);
    }
    return mix(smoothstep(0.,1.,s),1.,smoothstep(.69,.91,length(p.xz)*key.y));
}
float panel(vec3 r,vec3 axis,vec2 size,float b){
    vec3 x=normalize(cross(axis,vec3(0,1,0)));
    vec2 q=abs(vec2(dot(r,x),dot(r,cross(x,axis))))-size*dot(axis,r);
    return 1.-smoothstep(-b,b,max(q.x,q.y));
}
vec3 env(vec3 r,float b){
    vec3 c=vec3(.055,.069,.092)+vec3(.13,.15,.18)*smoothstep(.05,.98,r.y);
    c+=vec3(2.6,2.38,2.08)*panel(r,key,vec2(.64,.36),b);
    c+=vec3(.87,1.16,1.58)*panel(r,normalize(vec3(.83,.32,.37)),vec2(.19,1.35),b);
    c+=vec3(1.3,1.51,1.7)*panel(r,normalize(vec3(.25,.56,-.78)),vec2(.91,.095),b);
    c+=vec3(.76,.72,.66)*panel(r,normalize(vec3(-.85,.05,-.52)),vec2(.12,.83),b);
    return c;
}
vec3 metal(vec3 p,vec3 v,float solder){
    vec3 n=normalAt(p);
    float cap=smoothstep(.4,.9,n.y)*(1.-solder);
    float grain=noise3(p*98.);
    float shear=noise2(vec2(p.x*38.,(p.z+.24*p.x)*390.));
    grain=mix(grain,.38*grain+.62*shear,cap);
    float cloud=noise3(p*17.+grain*.23);
    vec3 tilt=vec3(cloud,noise3(p*28.),noise3(p*18.+3.))-.5;
    tilt+=vec3(grain,noise3(p*127.),noise3(p*165.))*.68-.34;
    vec2 wire=vec2(atan(p.z,p.x+1.e-8)*46.,p.y*7.);
    vec3 draw=vec3(-n.z,0,n.x)*(noise2(wire)+noise2(wire*1.76)-1.)*.13;
    n=normalize(n+mix(mix(draw,tilt*.24,cap),tilt*(.112+.32*cold),solder));
    vec3 r=reflect(-v,n);
    float rough=mix(.095,.17+.25*cold,solder)+.09*cap;
    vec3 c=env(r,rough);
    vec2 hit=p.xz+r.xz*p.y/max(-r.y,.02);
    vec3 board=mix(vec3(.32,.137,.04),vec3(.049,.092,.09),smoothstep(.35,.66,length(hit)));
    board+=vec3(.44,.47,.5)*panel(r,normalize(vec3(-.7,-.48,.46)),vec2(.45,.62),.2);
    board+=vec3(.95,1.04,1.18)*panel(r,normalize(vec3(.91,-.4,.02)),vec2(.216,.62),rough);
    board+=vec3(.35,.38,.4)*panel(r,normalize(vec3(-.13,-.65,.73)),vec2(.24,.62),rough);
    c=mix(board,c,smoothstep(-.22,.02,r.y));
    float micro=noise3(p*367.);
    float facet=noise3(p*55.+cloud*.67);
    c+=.068*(micro-.5)+.028;
    c*=1.+.23*solder*(facet-.5);
    // Amber contact line climbs a short distance up the toe.
    float toe=1.-smoothstep(.002,.012+.006*cloud,p.y);
    c=mix(c,c*vec3(.64,.32,.105)+vec3(.087,.027,.004),toe);
    c+=vec3(.23,.143,.045)*exp(-sq((p.y-.004-.002*cloud)/.0014));
    c*=1.-.30*exp(-max(p.y,0.)*46.);
    c*=mix(vec3(.73,.75,.78),vec3(.98,.4,.19),cap);
    c+=cap*vec3(.48,.16,.058)*(.4+grain);
    c*=1.+(.14+.31*cold)*(grain+cloud-1.);
    c=mix(c,vec3(.18+.22*max(0.,dot(n,key))),cold*solder*.44);
    return c*(.52+.48*smoothstep(.0,.068,p.y));
}
// Rosin pinned to mask, with a thicker rim and satellite droplets.
float film(vec2 q){
    float r=length(q);
    float d=.557-r+.135*(fbm2(q*6.)-.45)+.052*sin(8.*q.x+4.*q.y);
    float h=.011*smoothstep(0.,.032,d)+.009*exp(-sq((d-.022)/.016))*smoothstep(0.,.015,d);
    h+=.01*(1.-smoothstep(.375,.435,r));
    h*=.55+.76*fbm2(q*12.)+.15*noise2(q*36.);
    q=mat2(.8,.6,-.6,.8)*q+.033*vec2(noise2(q*9.),noise2(q*8.+7.));
    vec2 cell=floor(q*9.);
    float bead=length(fract(q*9.)-.22-.56*hash22(cell))-.18*sq(hash12(cell+3.));
    return max(h,.012*smoothstep(0.,.19,-bead)*smoothstep(.46,.57,r)*(1.-smoothstep(.59,.74,r)));
}
vec3 substrate(vec2 q,vec3 v){
    float r=length(q),vr=via(q),d=routes(q);
    float tr=1.-smoothstep(-.009,.01,d);
    float grain=noise2(q*287.);
    float silk=inside(legend(q)+.004*(grain-.5));
    vec3 green=mix(vec3(.006,.049,.036),vec3(.016,.134,.082),tr);
    green*=.79+.23*fbm2(q*18.)+.2*grain;
    vec3 base=mix(green,vec3(.68,.74,.65)*(.75+.4*grain),silk);
    float sh=visibility(vec3(q.x,.004,q.y));
    float light=.32+sh*key.y*.95;
    vec2 e=vec2(.002,0);
    vec2 grad=vec2(routes(q+e.xy)-d,routes(q+e.yx)-d)*180.*exp(-sq(d/.009));
    vec3 n=normalize(vec3(grad.x,1.,grad.y)+.07*vec3(grain-.5,0,noise2(q*215.)-.5));
    vec3 c=base*light+env(reflect(-v,n),.26)*.039*(.4+.6*sh);
    float land=min(r-.44,vr-.099);
    vec3 gold=vec3(1.,.58,.145)*(.42+grain*.32+env(reflect(-v,n),.22)*.52)*(.32+.68*sh);
    gold*=.74+.26*smoothstep(-.012,.0,land)+.32*exp(-sq((land+.003)/.0025));
    c=mix(c,gold,inside(land));
    c*=1.-.51*exp(-sq((land-.003)/.006));
    c=mix(c,vec3(.014,.008,.005)+gold*(.19+.47*sat(dot((q-(q.x<0.?A:B))/.046,-v.xz)))*smoothstep(.025,.046,vr),inside(vr-.046));
    if(r<.76){
        float h=film(q);
        vec2 g=vec2(film(q+e.xy)-film(q-e.xy),film(q+e.yx)-film(q-e.yx))/.004;
        vec3 fn=normalize(vec3(-g.x,1.,-g.y));
        float path=h/max(.45,-refract(-v,fn,1./1.54).y);
        vec3 trans=exp(-path*vec3(19.,78.,183.));
        float F=.045+.955*pow(1.-sat(dot(v,fn)),5.);
        vec3 resin=c*trans+vec3(.15,.041,.003)*(1.-trans.b)*(.35+.65*sh);
        // Gas pockets trapped in rosin. Refract the rim and leave a glint.
        vec2 z=q*32.+.24*vec2(noise2(12.*q),noise2(17.*q));
        vec2 b=fract(z)-.21-.58*hash22(floor(z));
        float rad=.187*sq(hash12(floor(z)+5.));
        float gap=length(b)-rad;
        float aa=px*32.;
        float bubble=(1.-smoothstep(-aa,aa,gap))*smoothstep(.025,.073,rad);
        float rim=smoothstep(-.068,.0,gap);
        resin*=1.-bubble*.68*rim;
        resin+=bubble*vec3(.9,.6,.23)*exp(-sq(length(b+rad*vec2(.42,-.44))/.041));
        resin+=env(reflect(-v,fn),.062)*F*2.3;
        c=mix(c,resin,smoothstep(.0,.002,h));
    }
    return c*(.42+.58*smoothstep(.31,.54,r));
}
vec3 render(vec2 uv){
    float phase=TAU*fract(uTime/3.);
    float az=.41+.29*sin(phase),el=.58+.112*cos(phase);
    vec3 v=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 right=vec3(cos(az),0,-sin(az));
    vec3 target=uCamMode==1?vec3(.186,.094,.245):vec3(0,.165,0);
    vec3 ro=target+v*3.6;
    v=normalize(v*3.6-(uv.x*right+uv.y*cross(v,right))*(uCamMode==1?.57:1.53));
    float end=ro.y/v.y,t=(ro.y-.78)/v.y;
    for(int i=0;i<112;i++){
        vec3 p=ro-v*t;
        if(t>end)break;
        vec2 j=joint(p);
        if(j.x<.0001)return metal(p,v,j.y);
        t+=max(j.x*.83,length(p.xz)-.445);
    }
    return substrate((ro-v*end).xz,v);
}
void main(){
    cold=smoothstep(0.,1.,uOpen);
    key=normalize(uLightMode==2?vec3(-1,.24,.25):uLightMode==3?vec3(-.31,.52,-1):vec3(-.68,.81,.55));
    px=(uCamMode==1?.52:1.24)/uResolution.y;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))-.5;
        c+=.25*render(uv+offset*.5/uResolution.y);
    }
    c=pow(acesToneMap(c*(1.-.37*dot(uv,uv))),vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}

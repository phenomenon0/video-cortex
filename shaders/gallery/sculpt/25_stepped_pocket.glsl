#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-00-common
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
// Shared constants, hashes, noise, Voronoi, and signed distance functions.
// Every lib/NN_*.glsl file depends on this one and on nothing else unless it
// says so in its header.

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ------------------------------------------------------------------ support
float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float hash13(vec3 q) { q = fract(q * .1031); q += dot(q, q.zyx + 31.32); return fract((q.x + q.y) * q.z); }
vec2  hash22(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
vec3  hash32(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
vec3  hash33(vec3 q) { q = fract(q * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yxx) * q.zyx); }

float vnoise(vec2 p) {
    vec2 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float vnoise(vec3 p) {
    vec3 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec2 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p; a *= .5; } return s; }
float fbm(vec3 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = p * 2.02 + vec3(3.1, 1.7, 5.3); a *= .5; } return s; }

mat2  rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.) / k; return min(a, b) - h * h * k * .25; }
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-25-stepped-pocket
// 25 · Pocket and rebate — two nesting cutter footprints on one face.
// Box/cylinder distance construction after Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
// Rounded-rectangle outline for a pocket machined with a round end mill.
// b gives OUTER half-sizes. Radius 0 yields a square design corner.
float pocketRectangle(vec2 p, vec2 b, float radius) {
    float r = clamp(radius, 0., max(min(b.x, b.y), 0.));
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r;
}
// outline < 0 in the outer pocket. z = 0 on the uncut face, +out.
// firstDepth controls the ledge, floorDepth the final floor (total depth).
// ledge is the inward offset to the deep pocket. Narrow regions of the
// outline naturally lose the deep tier. Pass a depth <= stock thickness
// minus the desired back wall for a blind cut. Constant offsets/levels
// preserve a conservative step bound in an orthonormal surface chart.
float steppedPocket(float stock, float outline, float z, float firstDepth, float floorDepth,
                    float ledge) {
    float cutter = 1e20;
    if (firstDepth > 0.) cutter = max(outline, -z - firstDepth);
    if (floorDepth > 0.) cutter = min(cutter, max(outline + max(ledge, 0.), -z - floorDepth));
    if (max(firstDepth, floorDepth) <= 0.) return stock;
    return max(stock, -cutter);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-examples-tool-studies
// Assembly and render controls are in sculpt/TOOLS.md.
// This fragment-stage example uses the common library's noise for finishes.
uniform vec2 uResolution;
uniform int uView;           // 0 hero, 1 grazing, 2 cutaway, 3 close-up
uniform float uLightAzimuth; // radians around the vertical axis
out vec4 fragColor;
uniform float uTime;
uniform float uOpen;
uniform int uCamMode, uLightMode;
mat2 lamps;
vec3 key;
bool section;
float well(vec2 q){return pocketRectangle(q,vec2(1.045,.60),.23);}
float slot(vec2 q){return length(vec2(max(abs(q.x)-.565,0.),abs(q.y)-.205))-.102;}
float mount(vec2 q){return length(abs(q)-vec2(1.135,.675))-.08;}

// Two 45-degree deburring cuts tangent to the stock and shoulder planes.
float rebate(float d,float edge,float z,float a,float b,float w,float lip){
    d=steppedPocket(d,edge,z,a,b,w);
    d=max(d,min(z+a,.7071067*(z-edge+lip)));
    return max(d,min(z+b,.7071067*(z+a-edge-w+.006)));
}
float part(vec3 p){
    float z=p.y-.28;
    float side=pocketRectangle(p.xz,vec2(1.33,.87),.145);
    float cap=abs(p.y)-.28;
    float d=-smin(-max(side,cap),-(side+cap+.027)*.7071067,.006);
    d=rebate(d,well(p.xz),z,.070,.238,.116,.014);
    d=rebate(d,slot(p.xz),z+.238,.050,.184,.039,.009);
    d=rebate(d,mount(p.xz),z,.052,.70,.036,.011);
    return section?max(d,-p.z):d;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    const float e=.001;
    return normalize(k.xyy*part(p+k.xyy*e)+k.yyx*part(p+k.yyx*e)
                    +k.yxy*part(p+k.yxy*e)+k.xxx*part(p+k.xxx*e));
}
float visibility(vec3 p,vec3 l,float width){
    float s=1.,t=.006;
    for(int i=0;i<38;i++){
        float h=part(p+t*l);
        s=min(s,width*h/t);
        if(h<.0003||t>2.6)break;
        t+=clamp(h,.004,.30);
    }
    return smoothstep(-.03,1.,s);
}
float sq(float a){return a*a;}
vec3 booth(vec3 p,vec3 r){
    vec3 q=normalize(r+.44*p);
    q.xz=lamps*q.xz;
    float top=smoothstep(.05,.52,q.y);
    float soft=exp(-sq((q.x+.61+.23*q.z)/.35)-sq((q.z+.42)/.62));
    float ribbon=exp(-sq((q.x-.24+.23*q.z)/.145));
    float side=exp(-sq((q.y-.15+.16*q.x)/.105));
    return vec3(.075,.103,.148)*(.45+top)
        +top*(vec3(1.63,1.46,1.25)*soft+vec3(.86,1.13,1.5)*ribbon)
        +side*vec3(.86,.95,1.07)+vec3(.45,.31,.18)*exp(-sq((q.z-.78)/.12));
}
vec3 shade(vec3 p,vec3 eye,float pixel){
    vec3 n=normalAt(p);
    float ao=1.;
    for(int i=1;i<=5;i++){
        float t=.016*float(i*i);
        ao-=.155*clamp(1.-part(p+t*n)/t,0.,1.);
    }
    float shadow=visibility(p+.002*n,key,4.);
    float w=well(p.xz),s=slot(p.xz),m=mount(p.xz);

    bool raw=w<.0145||m<.0115||(section&&p.z<.001);
    float bevel=smoothstep(.06,.36,abs(n.y))*smoothstep(.015,.19,1.-abs(n.y));
    bevel*=smoothstep(.0,.003,part(p+n*.006)+part(p-n*.006));
    vec3 tint=raw?vec3(.67,.71,.76):vec3(.053,.138,.177);
    tint=mix(tint,vec3(.76,.79,.81),bevel);
    // Face brush, contour passes on the ledge, nested end-mill passes in the well,
    // concentric spotfaces and horizontal flute traces along risers.
    float path=p.z;
    if(w<.016)path=p.y>.18?w:pocketRectangle(p.xz,vec2(.929,.484),.484);
    if(s<.012)path=s;
    if(m<.015)path=m;
    if(abs(n.y)<.5)path=p.y;
    if(section&&p.z<.001)path=p.x*.6+p.y;
    float fp=pixel/max(.15,abs(dot(n,eye)));
    vec2 uv=p.xz+p.y*vec2(.83,1.34);
    float tooth=(vnoise(vec2(path*146.,uv.x*4.))-.5)*(1.-smoothstep(.006,.016,fp))
              +.82*(vnoise(vec2(path*395.,uv.y*8.))-.5)*(1.-smoothstep(.002,.006,fp));
    float grit=vnoise(uv*249.)-.5;
    float grain=tooth+.43*grit;
    vec3 axis=abs(n.y)<.5?vec3(0,1,0):vec3(0,0,1);
    if(p.y<.15&&n.y>.85&&s>.012)axis=normalize(vec3(p.x-clamp(p.x,-.445,.445),.0001,p.z));
    vec3 ns=normalize(n+axis*grain*.045);
    vec3 r=reflect(-eye,ns);
    vec3 env=booth(p,r);
    float openSky=visibility(p+n*.003,r,5.);
    vec3 bounce=vec3(.17,.21,.24)*(.48+.52*max(n.y,0.));
    env=mix(bounce,env,.04+.96*openSky);
    float light=max(dot(n,key),0.)*shadow;
    vec3 c=tint*(env*(.5+.5*shadow)+.035+.096*light);
    c+=vec3(.046,.052,.059)*(1.-abs(n.y))*(.5+light);
    return c*ao*ao*(1.+.34*grain+.48*bevel);
}
vec3 samplePart(vec2 xy){
    vec2 uv=(2.*xy-uResolution)/uResolution.y;
    float a=TAU*fract(uTime/3.);
    float yaw=.414+.245*sin(a-2.51), elev=.783+.110*cos(a-2.51);
    vec3 target=vec3(0,-.082,0);
    float zoom=.326;
    if(uView==1){elev=.265+.05*cos(a);zoom=.31;}
    if(section){yaw=PI-yaw;elev=.43+.08*cos(a);target.z=.39;}
    if(uCamMode==1||uView==3){zoom=.12;target=vec3(.76,.15,.39);}
    vec3 back=vec3(sin(yaw)*cos(elev),sin(elev),cos(yaw)*cos(elev));
    vec3 x=normalize(cross(vec3(0,1,0),back));
    vec3 ro=target+back*4.85;
    vec3 rd=normalize(-back+zoom*(uv.x*x+uv.y*cross(back,x)));
    float endT=rd.y<0.?(-.28-ro.y)/rd.y:100.;
    float t=3.16;
    for(int i=0;i<180;i++){
        vec3 p=ro+t*rd;
        float h=part(p);
        if(t>=endT||t>6.54)break;
        if(h<.00009)return shade(p,-rd,2.*zoom*t/uResolution.y);
        t+=h*.94;
    }
    vec3 q=ro+min(endT,15.)*rd;
    float sh=visibility(q+vec3(0,.001,0),key,3.);
    float ao=smoothstep(.0,.47,part(q));
    float paper=.81+.27*vnoise(q.xz*185.)+.12*vnoise(q.xz*6.);
    return vec3(.045,.054,.063)*paper*(.21+.79*sh)*(.27+.73*ao)
           *(.38+.62*exp(-.28*dot(q.xz,q.xz)));
}
void main(){
    section=uView==2||uOpen>.5;
    float turn=uLightAzimuth+(uLightMode==2?1.1:uLightMode==3?-.95:0.);
    lamps=rot2(-turn);
    key=normalize(vec3(-.74,uLightMode==2?.24:1.,-.56));
    key.xz=transpose(lamps)*key.xz;
    vec2 off=vec2(.375,-.125);
    vec3 c=.25*(samplePart(gl_FragCoord.xy+off)+samplePart(gl_FragCoord.xy-off));
    off=vec2(-off.y,off.x);
    c+=.25*(samplePart(gl_FragCoord.xy+off)+samplePart(gl_FragCoord.xy-off));
    // Filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-00-common
// Regions are negative inside. Priority is inclusion, liquid, glass, air.
// All lengths use the same scene units. Y=0 is the receiver plane.
uniform float uTime;
const float miss = 100.;
const float hitEps = .00022;
uniform float uLightAzimuth; // radians, shared by receiver and camera passes
vec3 sunDirection() {
    float c = cos(uLightAzimuth), s = sin(uLightAzimuth);
    vec2 h = mat2(c, s, -s, c) * vec2(-.44, .176);
    return normalize(vec3(h.x, .88, h.y));
}
struct Media {
    vec3 field;
};
float roundBox(vec3 p, vec3 halfSize, float radius) {
    vec3 q = abs(p) - halfSize + radius;
    return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.) - radius;
}
float capped(vec2 q) {
    return length(max(q, 0.)) + min(max(q.x, q.y), 0.);
}
float cylinder(vec3 p, float r, float bottom, float top) {
    return capped(vec2(length(p.xz) - r, max(bottom - p.y, p.y - top)));
}
// Cone taper is dr/dy. The slope correction bounds the radial gradient.
float shellBand(vec3 p, float radius, float slope, float bottom, float top, float rounding) {
    float side = (length(p.xz) - (radius + p.y * slope)) / sqrt(1. + slope * slope);
    return capped(vec2(side, max(bottom - p.y, p.y - top)) + rounding) - rounding;
}
// Exponential capillary-rise profile. Parameters describe an illustrative
// wetting surface, rather than a solved Young-Laplace boundary problem.
float wetSurface(float y, float level, float wallGap, float rise, float falloff) {
    return (y - level - rise * exp(-max(0., wallGap) / falloff)) /
           sqrt(1. + rise * rise / (falloff * falloff));
}
struct Vessel {
    float glass;
    float cavity;
    float wallGap;
};
Vessel cup(vec3 p, float r, float slope, float h, float wall, float base) {
    float outer = shellBand(p, r, slope, .005, h, .023);
    float cavity = shellBand(p, r - wall, slope, base, h + .30, .016);
    return Vessel(max(outer, -cavity), cavity, r - wall + slope * p.y - length(p.xz));
}
Media filled(Vessel v, vec3 p, float level, float rise) {
    return Media(vec3(v.glass, max(v.cavity, wetSurface(p.y, level, v.wallGap, rise, .055)), miss));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-07-dye-cuvette
// Dye Cuvette
const vec3 cameraSetup = vec3(0.78, 3.48, 1.77); // target height, focal length, eye height
const float liquidIOR = 1.337, inclusionIOR = 1.0;
const vec3 liquidAbsorption = vec3(0.16, 2.6, 1.04);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = false;
// Plane offsets shared with the ray clipper. The wide facets carry
// a narrower secondary polish on both shoulders.
float shell(vec3 p,bool bore){
    vec2 v=abs(p.xz);
    vec2 q=v-(bore?vec2(.615,.24):vec2(.67,.29));
    float w=max(max(q.x,q.y),.70710678*(q.x+q.y+(bore?.013:.057)));
    if(!bore) w=max(w,.92387953*(max(q.x,q.y)+.41421356*min(q.x,q.y)+.026));
    float cap=bore?.110-p.y:max(-p.y,p.y-1.515);
    return max(max(w,cap),.70710678*(w+cap+(bore?.012:.010)));
}
float levelAt(vec2 p){
    vec2 gap=max(vec2(0),vec2(.615,.24)-abs(p));
    vec2 lift=exp(-gap/.043);
    return 1.20+.030*(lift.x+lift.y);
}
Media regions(vec3 p){
    float cavity=shell(p,true);
    return Media(vec3(max(shell(p,false),-cavity),max(cavity,(p.y-levelAt(p.xz))*.70),miss));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-transport
// Shared by camera and light paths, after the chosen scene module.
int mediumAt(vec3 f) {
    return f.z < 0. ? 3 : (f.y < 0. ? 2 : (f.x < 0. ? 1 : 0));
}
float ior(int id, int band) {
    if (id == 1)
        return dispersive ? (band == 0 ? 1.510 : (band == 1 ? 1.522 : 1.541)) : 1.515;
    return id == 2 ? liquidIOR : (id == 3 ? inclusionIOR : 1.);
}
vec3 absorption(int id) {
    return id == 1 ? vec3(.038, .010, .015)
                   : (id == 2 ? liquidAbsorption : (id == 3 ? inclusionAbsorption : vec3(0.)));
}
float boundaryValue(vec3 p, int id) {
    return regions(p).field[id - 1];
}
vec3 boundaryNormal(vec3 p, int id) {
    vec2 e = vec2(.00024, 0.);
    vec3 g = vec3(boundaryValue(p + e.xyy, id) - boundaryValue(p - e.xyy, id),
                  boundaryValue(p + e.yxy, id) - boundaryValue(p - e.yxy, id),
                  boundaryValue(p + e.yyx, id) - boundaryValue(p - e.yyx, id));
    return g * inversesqrt(max(dot(g, g), 1.e-20));
}
float fresnelPair(float ci, float eta, out float ct) {
    if (eta == 1.) {
        ct = ci;
        return 0.;
    }
    float sin2 = eta * eta * max(0., 1. - ci * ci);
    ct = sqrt(max(0., 1. - sin2));
    if (sin2 >= 1.)
        return 1.;
    float rs = (eta * ci - ct) / max(eta * ci + ct, 1.e-8);
    float rp = (ci - eta * ct) / max(ci + eta * ct, 1.e-8);
    return .5 * (rs * rs + rp * rp);
}
// Intersect each convex shell as an interval. For a plane n.p <= h
// the entering and leaving bounds depend only on the sign of n.d.
void clipFace(float gap,float speed,inout vec2 span){
    float t=gap/(abs(speed)<1.e-8?1.e-8:speed);
    if(speed< -1.e-8) span.x=max(span.x,t);
    else if(speed>1.e-8) span.y=min(span.y,t);
    else if(gap<0.) span=vec2(miss,-miss);
}
vec2 bounds(vec3 o,vec3 d,bool bore){
    vec2 s=vec2(-miss,miss);
    float bottom=bore?.11:0., bevel=bore?.012:.010;
    clipFace(o.y-bottom,-d.y,s);
    if(!bore)clipFace(1.515-o.y,d.y,s);
    for(int k=0;k<16;k++){
        if(bore && (k&1)==1) continue;
        float angle=float(k)*.3926990817;
        vec2 n=vec2(cos(angle),sin(angle));
        float h=dot(abs(n),bore?vec2(.615,.24):vec2(.67,.29));
        if((k&3)==2)h-=.70710678*(bore?.013:.057);
        if((k&1)==1)h-=.92387953*.026;
        float g=h-dot(n,o.xz),v=dot(n,d.xz);
        clipFace(g,v,s);
        clipFace(g+o.y-bottom-bevel,v-d.y,s);
        if(!bore)clipFace(g+1.515-o.y-bevel,v+d.y,s);
    }
    return s;
}
float freeGap(vec3 p){return p.y-levelAt(p.xz);}
bool crossing(vec3 o,vec3 d,int before,out float travel,out int after,out vec3 n){
    vec2 outer=bounds(o,d,false),inner=bounds(o,d,true);
    bool inside=inner.x<0. && inner.y>0.;
    travel=miss;
    after=1;
    if(before==1){
        travel=outer.y;
        after=0;
        if(inner.x>0. && inner.y>inner.x && inner.x<travel){
            travel=inner.x;
            if(freeGap(o+d*travel)<0.)after=2;
        }
    }else{
        if(inside){
            if(inner.y<outer.y && inner.y>outer.x)travel=inner.y;
        }else if(outer.x>0. && outer.x<outer.y && !(inner.x<outer.x && outer.x<inner.y))
            travel=outer.x;
        else if(inner.y>0. && inner.x<inner.y && inner.y<outer.y && inner.y>outer.x)
            travel=inner.y;
        // The free surface is concave when viewed from above. Search
        // only its narrow vertical envelope, including both contact lines.
        float a=0.,b=min(travel,inner.y);
        if(abs(d.y)>.00001){
            vec2 r=(vec2(1.1999,1.261)-o.y)/d.y;
            a=max(a,min(r.x,r.y)); b=min(b,max(r.x,r.y));
        }
        a=max(a,inner.x);
        if(b>a && (abs(d.y)>.00001 || abs(o.y-1.23)<.031)){
            for(int k=1;k<=12;k++){
                float t=mix(a,b,float(k)/12.);
                if((freeGap(o+t*d)<0.)!=(before==2)){
                    float lo=mix(a,b,float(k-1)/12.);
                    for(int j=0;j<11;j++){
                        float m=.5*(lo+t);
                        if((freeGap(o+m*d)<0.)==(before==2))lo=m;else t=m;
                    }
                    travel=t;after=2-before;break;
                }
            }
        }
    }
    if(travel>=miss || travel<=0.)return false;
    vec3 p=o+travel*d;
    n=boundaryNormal(p,(before==1 || after==1)?1:2);
    if(dot(n,d)>0.)n=-n;
    return true;
}
float sq(float x){return x*x;}
uniform int uCamMode,uLightMode;
vec3 chartSky(vec3 d){
    float a=atan(d.x,d.z+1.e-8);
    float side=uLightMode==2?1.8:1.;
    float band=smoothstep(.035,.26,d.y)*(1.-smoothstep(.65,.95,d.y));
    vec3 sky=mix(vec3(.012,.026,.05),vec3(.56,.74,.93),smoothstep(.18,.94,d.y));
    sky+=vec3(.16,.23,.35)*exp(-sq((d.y-.24)/.22))*smoothstep(.22,.96,-d.z);
    sky+=band*(vec3(7.,8.,9.)*(1.-smoothstep(.045,.063,abs(a-1.30)))*side
        +vec3(9.,8.,7.)*(1.-smoothstep(.075,.11,abs(a+1.02)))
        +vec3(3.,4.,5.)*(1.-smoothstep(.09,.13,abs(a+2.05))));
    return sky+vec3(2.5)*smoothstep(.83,.99,d.y);
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-render
uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug;
out vec4 fragColor;
vec3 studio(vec3 o,vec3 d){
    // Finite vertical strip cards. Their reflections travel across the planar windows.
    vec3 cards=vec3(0.);
    if(d.z>.12){
        vec2 uv=o.xy+(2.25-o.z)*d.xy/d.z;
        float height=smoothstep(.04,.82,uv.y);
        float diffuse=exp(-sq((uv.x+2.47)/.48));
        float strip=1.-smoothstep(.038,.074,abs(uv.x+2.28));
        cards=height*vec3(.76,.89,1.)*(.89*diffuse+2.75*strip);
        cards+=height*vec3(2.7,2.28,1.95)*exp(-sq((uv.x-1.18)/.14));
    }
    if(d.y>=-.0001)return chartSky(d)+cards;
    vec2 p=o.xz-d.xz*(o.y/d.y);
    float r=length(p);
    if(r>16.)return chartSky(d)+cards;
    vec2 sun=sunDirection().xz/sunDirection().y;
    if(uLightMode==2)sun=vec2(-1.35,-.25);
    if(uLightMode==3)sun=vec2(.12,-.72);
    vec2 q=abs(p)-vec2(.67,.29);
    float dist=max(max(q.x,q.y),.7071*(q.x+q.y+.057));
    float contact=1.-.66*exp(-max(dist,0.)*27.);
    vec2 key=(p+vec2(.68,.94))*vec2(1.03,1.56);
    float sweep=exp(-.28*dot(key,key));
    vec3 paper=mix(vec3(.016,.028,.059),vec3(.84,.92,.97),sweep);
    if(uLightMode==2)paper*=.47;
    if(uLightMode==3)paper*=1.55;
    // Finite source penumbra and path length through the projected dye column.
    vec2 inv=sign(sun+1.e-7)/max(abs(sun),vec2(.0001));
    vec2 center=-p*inv,halfSpan=abs(inv)*vec2(.615,.24);
    vec2 lo=center-halfSpan,hi=center+halfSpan;
    float enter=max(.11,max(lo.x,lo.y)),leave=min(1.20,min(hi.x,hi.y));
    float path=max(0.,leave-enter);
    vec3 trans=exp(-liquidAbsorption*path*length(vec3(sun,1.))*1.45);
    vec3 illum=.18+.82*trans;
    float focus=abs(abs(p.y+sun.y*1.18)-.24);
    float line=exp(-sq(focus/.026))*(1.-smoothstep(.55,.67,abs(p.x+sun.x*1.18)));
    illum+=vec3(1.,.025,.18)*line*1.15;
    illum+=vec3(.42,.085,.165)*exp(-sq((dist-.025)/.019))*smoothstep(-.2,.2,-dot(p,sun));
    vec2 uv=p/5.6+.5;
    if(uHasReceiver && all(greaterThan(uv,vec2(0))) && all(lessThan(uv,vec2(1))))
        illum+=texture(uReceiver,uv).rgb;
    vec3 horizon=mix(vec3(.024,.044,.074),vec3(.13,.22,.34),smoothstep(-.15,.08,d.y));
    return cards+mix(paper*illum*contact,mix(horizon,chartSky(d),smoothstep(6.,16.,r)),smoothstep(2.,5.,r));
}
float stroke(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
// Thin transfer lettering beside each whole millilitre.
float digit(vec2 p,int number){
    vec2 A=vec2(-.29,.48),B=vec2(.29,.48),C=vec2(-.29,0),D=vec2(.29,0);
    vec2 E=vec2(-.29,-.48),F=vec2(.29,-.48);
    if(number==1)return min(stroke(p,vec2(-.21,.29),vec2(.045,.48)),stroke(p,vec2(.045,.48),vec2(.045,-.48)));
    if(number==4)return min(stroke(p,B,F),min(stroke(p,B,C-vec2(.065,.11)),stroke(p,C-vec2(.065,.11),D+vec2(.08,-.11))));
    if(number==7)return min(stroke(p,A,B),stroke(p,B,vec2(-.14,-.48)));
    float r=min(stroke(p,A,B),stroke(p,E,F));
    if(number==2)return min(r,stroke(p,B,E));
    if(number==3)return min(r,min(stroke(p,B,F),stroke(p,vec2(-.16,0),D)));
    return min(r,min(stroke(p,A,number==6?E:C),min(stroke(p,C,D),stroke(p,D,F))));
}
float graduation(vec3 p,vec3 n){
    if(n.z<.999 || p.z<.289 || p.x>-.33 || p.x<-.57)return 0.;
    // 10 mm optical path. Volume increments of 0.2 ml.
    float pos=(p.y-.11)*26.693;
    float k=floor(pos+.5);
    if(k<5. || k>35.)return 0.;
    bool major=mod(k,5.)<.5;
    float x=p.x+.54;
    float e=max(abs(pos-k)/26.693-(major?.0029:.0018),max(-x,x-(major?.129:.063)));
    if(major)e=min(e,.043*(digit(vec2(x-.174,(pos-k)/26.693)/.043,int(k/5.))-.066));
    return .79*(1.-smoothstep(-.001,.001,e));
}
// Follow a first-generation reflected branch through the actual specimen.
// Later ordinary reflections in this secondary path use the studio environment;
// total internal reflections continue on the same path without losing energy.
uniform bool uFastReflection;
vec3 reflectedPath(vec3 o, vec3 d, int medium, int band) {
    vec3 throughput = vec3(1.), result = vec3(0.);
    for (int j = 0; j < 12; j++) {
        float t;
        int next;
        vec3 n;
        if (!crossing(o, d, medium, t, next, n)) {
            if (medium == 0)
                result += throughput * studio(o, d);
            break;
        }
        throughput *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + n * .00075;
        } else {
            result += throughput * F * chartSky(reflect(d, n));
            throughput *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - n * .00075;
        }
    }
    return result;
}
vec3 cameraPath(vec3 o, vec3 d, int band, out int count) {
    int medium = 0;
    vec3 weight = vec3(1.), radiance = vec3(0.);
    count = 0;
    for (int i = 0; i < 18; i++) {
        float t;
        int next;
        vec3 n;
        if (!crossing(o, d, medium, t, next, n)) {
            if (medium == 0 && uDebug != 2)
                radiance += weight * studio(o, d);
            break;
        }
        if(i==0 && uDebug==0){
            float ink = n.y>.99 ? .34 : graduation(o+t*d,n);
            radiance += ink*vec3(.86,.94,1.);
            weight *= 1.-ink;
        }
        count++;
        weight *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + .00075 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > .00001) {
                vec3 reflected =
                    uFastReflection || F < .009 || i > 5 ? chartSky(r) : reflectedPath(p + .00075 * n, r, medium, band);
                radiance += weight * F * reflected;
            }
            weight *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - .00075 * n;
        }
    }
    return radiance;
}
// Filmic mapping after Krzysztof Narkowicz.
vec3 render(vec2 pixel){
    float phase=6.28318530718*fract(uTime/3.);
    float angle=.46-.34*cos(phase);
    vec3 target=vec3(0.,cameraSetup.x,0.);
    if(uCamMode==1)target=vec3(.31,1.27,.08);
    vec3 eye=vec3(3.86*sin(angle),cameraSetup.z+.36+.29*sin(phase),3.86*cos(angle));
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0)));
    vec2 uv=(2.*pixel-uResolution)/min(uResolution.y,uResolution.x*.84);
    vec3 d=normalize(uv.x*right+uv.y*cross(right,f)+cameraSetup.y*(uCamMode==1?2.45:1.)*f);
    int count;
    vec3 L=cameraPath(eye,d,1,count);
    if(uDebug==1)return vec3(float(count)/18.);
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    L=max(L,vec3(.002));
    return pow(clamp((L*(2.51*L+.03))/(L*(2.43*L+.59)+.14),0.,1.),vec3(1./2.2));
}
void main(){
    vec2 p=gl_FragCoord.xy;
    vec2 a=vec2(.375,.125),b=vec2(-.125,.375);
    fragColor=vec4(.25*(render(p+a)+render(p-a)+render(p+b)+render(p-b)),1.);
}

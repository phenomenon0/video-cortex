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
float smax(float a, float b, float k) { return -smin(-a, -b, k); }
// Box and capped cylinder formulas by Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
float sdBox(vec3 p, vec3 b) { vec3 q = abs(p) - b; return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.); }
float sdCylinder(vec3 p, float r, float h) { vec2 d = vec2(length(p.xz) - r, abs(p.y) - h); return min(max(d.x, d.y), 0.) + length(max(d, 0.)); }
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-28-scallop-gouge
// 28 · Directional spoon gouge — a round nose enters stock, bites, then lifts.
// a,b are the ends of one straight stroke in a tangent-plane chart. Separate
// entry and exit lengths place the deepest part forward or aft. depth is
// limited to one nose radius (a shallow U cut, no undercut). The two ramps
// share the length proportionally if their nominal lengths overlap.
// Return a conservative cut field for constant chart scale 1. A C2 ramp has
// peak slope 1.875; dividing by 1 + max depth slope bounds the varying tool
// field. Combine passes with max(stock,-cutter), so overlapping cuts remove
// stock once. Rounded end caps are used when either ramp length is zero.
float scallopGouge(float stock, vec2 uv, float z, vec2 a, vec2 b, float radius, float depth, float entry,
                   float exitRun) {
    vec2 delta = b - a;
    float span = length(delta);
    if (span <= 1e-7 || radius <= 0. || depth <= 0.) return stock;
    vec2 ramps = max(vec2(entry, exitRun), 0.);
    ramps *= min(1., span / max(ramps.x + ramps.y, 1e-8));
    float t = clamp(dot(uv - a, delta / span), 0., span);
    float phase = 1.;
    if (ramps.x > 0.) phase = min(phase, t / ramps.x);
    if (ramps.y > 0.) phase = min(phase, (span - t) / ramps.y);
    float relief = min(depth, radius);
    float bite = relief * phase * phase * phase * (10. + phase * (-15. + 6. * phase));
    vec2 across = uv - (a + delta * (t / span));
    float cut = length(vec3(across, min(z - radius + bite, 0.))) - radius;
    float slope = 0.;
    if (ramps.x > 0.) slope = 1.875 * relief / ramps.x;
    if (ramps.y > 0.) slope = max(slope, 1.875 * relief / ramps.y);
    return max(stock, -cut / (1. + slope));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-examples-tool-studies
// Assembly and render controls are in sculpt/TOOLS.md.
// This fragment-stage example uses the common library's noise for finishes.
uniform vec2 uResolution;
uniform int uView;           // 0 hero, 1 grazing, 2 cutaway, 3 close-up
uniform float uLightAzimuth; // radians around the vertical axis
out vec4 fragColor;
uniform float uTime;
uniform int uCamMode;
uniform int uLightMode;

float sq(float x){return x*x;}
float outline(vec2 p){
    vec2 q=abs(p)-vec2(.90,.412);
    return length(max(q,0.))+min(max(q.x,q.y),0.)-.43;
}
float tray(vec3 p){
    float edge=outline(p.xz);
    float d=smax(edge,p.y-.238,.078);
    d=smax(d,-p.y-.225,.055);
    d=smax(d,.79*edge-.61*p.y-.003,.072);
    if(uView==2)d=max(d,-p.z);
    if(edge>-.058 || p.y<-.095 || p.y>.37)return d;
    vec2 uv=p.xz;
    float r=length(uv/vec2(1.20,.712));
    float deck=.238-.227*sq(max(1.-r*r,0.));
    float z=p.y-deck;
    vec2 sqAxes=vec2(1.44,.506944);
    float groove=abs(r-1.)*(max(.01,r)/max(.01,length(uv/sqAxes)));
    d=max(d,(z+.016-1.25*groove)*.62);
    d=max(d,z*.87);
    if(r>.963 || z<-.067)return d;
    vec2 chart=uv-vec2(0.,.035*sin(3.2*uv.x+uv.y*2.)+.017*sin(5.2*uv.x-uv.y*4.));
    float row=floor(chart.y/.114+.5);
    for(int j=-1;j<=1;j++){
        float k=row+float(j);
        float shift=.164*mod(k,2.)+.105*(hash12(vec2(k,4.82))-.5);
        float col=floor((uv.x-shift)/.327+.5);
        for(int i=-1;i<=1;i++){
            vec2 id=vec2(col+float(i),k);
            vec3 h=hash32(id+12.);
            vec2 c=id*vec2(.327,.114)+vec2(shift,0.)+(h.xy-.5)*vec2(.076,.034);
            vec2 q=chart-c;
            if(abs(q.x)>.273 || abs(q.y)>.136)continue;
            vec2 axis=normalize(vec2(1.,.16*(h.z-.5)+.075*sin(5.*c.y+2.*c.x)));
            float depth=(.022+.016*h.y)*(1.-smoothstep(.78,.96,r));
            float cut=scallopGouge(-2.,chart,z,c-(.18+.045*h.x)*axis,c+(.229+.035*h.y)*axis,
                .117,depth,.116+.05*h.z,.256);
            // Small nicks on the edge leave parallel tracks on the cut only.
            float transverse=dot(q,vec2(-axis.y,axis.x));
            float score=vnoise(vec2(309.*transverse,1.3+2.5*q.x));
            d=max(d,(cut+.00023*(score-.5)*smoothstep(0.,.014,depth))*.72);
        }
    }
    return d;
}
vec3 normalAt(vec3 p,float e){
    vec2 k=vec2(1,-1);
    return normalize(k.xyy*tray(p+e*k.xyy)+k.yyx*tray(p+e*k.yyx)+
                     k.yxy*tray(p+e*k.yxy)+k.xxx*tray(p+e*k.xxx));
}
float shade(vec3 p,vec3 l){
    float t=.009,s=1.;
    for(int i=0;i<44;i++){
        vec3 q=p+t*l;
        if(q.y>.58)break;
        float d=tray(q);
        s=min(s,8.*max(d,0.)/t);
        if(s<.001)break;
        t+=clamp(.85*d,.003,.22);
    }
    return smoothstep(0.,1.,s);
}
vec3 wood(vec3 p,inout vec3 n,float pixel){
    vec3 q=p;
    q.y+=.039*p.x+.035*vnoise(p*2.7)+.009*vnoise(p*vec3(4,12,11));
    q.z+=.056*sin(2.4*p.x)+.015*vnoise(p*5.);
    // Off-centre log. Radial deviations change annual spacing and follow
    // the fibres where the spoon intersects the growth layers obliquely.
    vec2 radial=q.yz+vec2(.38,.16);
    float radius=length(radial);
    float growth=radius*15.+1.85*vnoise(vec2(radius*3.,.42))+.26*vnoise(vec2(radius*14.,.7));
    float ring=fract(growth+.12*vnoise(q*vec3(5,34,39)));
    float late=smoothstep(.32,.94,ring)*(1.-smoothstep(.91,1.,ring));
    float fibre=vnoise(q*vec3(10,193,245));
    float streak=vnoise(q*vec3(1.8,41,54));
    float pore=smoothstep(.69,.92,vnoise(q*vec3(37,372,456)));
    float fuzz=vnoise(q*vec3(73,630,730))-.5;
    float visible=1.-smoothstep(.002,.006,pixel);
    vec3 axis=vec3(.02,normalize(radial));
    vec3 bump=axis*(.133*(fibre-.5)-.039*late)+vec3(0,.078,.13)*(pore+fuzz)*visible;
    n=normalize(n+bump-dot(n,bump)*n);
    float dark=.31*late+.26*(1.-streak)+.24*fibre+.28*pore+.16*fuzz;
    vec3 base=mix(vec3(.374,.141,.056),vec3(.05,.014,.005),clamp(dark,0.,1.));
    return base*(.54+.74*vnoise(q*vec3(1.3,7,10)));
}
// Filmic curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
vec3 film(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455));
}
vec3 sampleTray(vec2 coord){
    vec2 uv=(2.*coord-uResolution)/uResolution.y;
    vec3 target=vec3(0,.044,0),eye=vec3(1.48,3.74,3.66);
    if(uView==1)eye=vec3(1.48,1.45,5.17);
    if(uView==2)eye=vec3(1.30,2.32,-4.42);
    if(uView==3 || uCamMode==1){
        target=vec3(.15,.079,.016);
        eye=target+vec3(.57,1.23,1.56);
    }
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    vec3 ray=normalize(f+.244*(uv.x*right+uv.y*up));
    float bottom=(-.225-eye.y)/ray.y;
    float t=(.239-eye.y)/ray.y;
    for(int j=0;j<260;j++){
        vec3 q=eye+t*ray;
        float d=tray(q);
        if(d<.00008 || t>=bottom)break;
        t+=.84*d;
    }
    bool floorHit=t>=bottom-.0001;
    vec3 p=eye+min(t,bottom)*ray;
    float phase=TAU*fract(uTime/3.);
    float angle=uLightAzimuth+.94*sin(phase)-.62;
    vec3 l=vec3(-.9,.88+.17*cos(phase),-.55);
    if(uLightMode==2)l=vec3(-1,.24,-.2);
    if(uLightMode==3)l=vec3(.12,.48,-1.);
    l.xz=rot2(angle)*l.xz;
    l=normalize(l-.15*p);
    float pixel=.488*t/uResolution.y;
    vec3 n=floorHit?vec3(0,1,0):normalAt(p,max(.00045,pixel*.39));
    float shadow=shade(p+n*.0024,l);
    float ao=1.;
    vec3 base;
    if(floorHit){
        float gap=outline(p.xz)+.155;
        if(uView==2)gap=max(gap,-p.z);
        ao=1.-.92*exp(-max(gap,0.)*6.);
        base=vec3(.032,.044,.052)*(.65+.57*fbm(p.xz*4.)+.18*vnoise(p.xz*172.));
    }else{
        for(int i=1;i<=5;i++){
            float s=.011*float(i*i);
            ao-=.086*max(0.,1.-tray(p+n*s)/s);
        }
        ao*=.54+.46*smoothstep(-.24,-.047,p.y);
        base=wood(p,n,pixel);
    }
    vec3 h=normalize(l-ray);
    float diffuse=max(0.,dot(n,l))*shadow;
    vec3 radiance=base*(vec3(.25,.285,.34)*(.82+.48*n.y+.36*n.z)+1.52*diffuse*vec3(1.,.926,.79));
    if(!floorHit){
        float gloss=pow(max(0.,dot(h,n)),64.);
        float silk=exp(-sq(dot(h-n,normalize(vec3(1.,.06,.05)))/.32)
                       -sq(length(h-n)/.45));
        radiance+=base*silk*diffuse*.38;
        float fill=pow(max(0.,dot(n,normalize(vec3(.83,.37,.35)-ray))),38.);
        radiance+=vec3(1.,.92,.79)*.235*gloss*shadow+vec3(.075,.091,.112)*fill;
    }
    return film(radiance*ao*(1.-.09*dot(uv,uv)));
}
void main(){
    vec3 c=.5*(sampleTray(gl_FragCoord.xy+vec2(.23,.21))+sampleTray(gl_FragCoord.xy-vec2(.23,.21)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}

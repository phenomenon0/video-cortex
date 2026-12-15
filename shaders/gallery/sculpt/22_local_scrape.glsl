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
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-22-local-scrape
// 22 · Local planar scrape — a finite flat-ended tool with a rounded rim.
// Box/cylinder distance construction after Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
// toolPoint is in an orthonormal tool frame. XY lies in the finished plane;
// +Z points out of the stock. radius is the outer footprint; the exactly
// planar land extends to radius - shoulder. reach limits the tool on +Z:
// an overhanging wall beyond reach survives. Place the plane at the desired
// depth. Pass the previous stock field to compose another stroke.
// Returns intersection(stock, complement(tool)), a 1-Lipschitz field when
// stock is 1-Lipschitz. A positive shoulder rounds both ends of the tool.
float localScrape(float stock, vec3 toolPoint, float radius, float reach, float shoulder) {
    if (radius <= 0. || reach <= 0.) return stock;
    float r = clamp(shoulder, 0., min(radius, .5 * reach));
    vec2 q = vec2(length(toolPoint.xy) - radius, abs(toolPoint.z - .5 * reach) - .5 * reach) + r;
    float tool = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r;
    return max(stock, -tool);
}

// Translate the same cutter along its local X axis. halfTravel measures the
// distance from the stroke centre to each cap centre. Its swept planar land
// has straight sides, two round ends, and the same bounded axial reach.
float localScrapeStroke(float stock, vec3 toolPoint, float halfTravel, float radius, float reach,
                        float shoulder) {
    float travel = max(halfTravel, 0.);
    toolPoint.x -= clamp(toolPoint.x, -travel, travel);
    return localScrape(stock, toolPoint, radius, reach, shoulder);
}
vec3 noisePlaneSample(vec4 corners, vec2 weight, vec2 slope) {
    // Corners run left-to-right in the lower row, then left-to-right in the upper row.
    vec2 rows = mix(corners.xz, corners.yw, weight.x);
    float value = mix(rows.x, rows.y, weight.y);
    vec2 rowDifferences = corners.yw - corners.xz;
    float dx = mix(rowDifferences.x, rowDifferences.y, weight.y) * slope.x;
    return vec3(value, dx, (rows.y - rows.x) * slope.y);
}

vec3 noised(vec2 p) {
    vec2 base = floor(p);
    vec2 t = p - base;
    vec2 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec2 bell = t * (1. - t);
    vec4 samples = vec4(hash12(base), hash12(base + vec2(1, 0)),
                        hash12(base + vec2(0, 1)), hash12(base + vec2(1, 1)));
    return noisePlaneSample(samples, weight, 30. * bell * bell);
}

vec4 noised(vec3 p) {
    vec3 base = floor(p);
    vec3 t = p - base;
    vec3 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec3 bell = t * (1. - t);
    vec3 slope = 30. * bell * bell;
    vec4 bottom = vec4(hash13(base), hash13(base + vec3(1, 0, 0)),
                       hash13(base + vec3(0, 1, 0)), hash13(base + vec3(1, 1, 0)));
    vec4 top = vec4(hash13(base + vec3(0, 0, 1)), hash13(base + vec3(1, 0, 1)),
                    hash13(base + vec3(0, 1, 1)), hash13(base + vec3(1, 1, 1)));
    vec3 lower = noisePlaneSample(bottom, weight.xy, slope.xy);
    vec3 upper = noisePlaneSample(top, weight.xy, slope.xy);
    return vec4(mix(lower, upper, weight.z), (upper.x - lower.x) * slope.z);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-examples-tool-studies
// Limestone blank on slate. Filmic curve after Krzysztof Narkowicz.
uniform vec2 uResolution;
uniform float uTime,uLightAzimuth;
uniform int uView,uLightMode,uCamMode;
out vec4 fragColor;
const vec3 R=vec3(1.16,.745,.88), C=vec3(0,.13,0);
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
vec3 across,along;
void stroke(inout float d,vec3 p,vec3 axis,float tilt,float depth,float travel,float radius,bool record){
    vec3 n=normalize(axis), t=normalize(cross(vec3(0,1,0),n));
    t=t*cos(tilt)+cross(n,t)*sin(tilt);
    vec3 b=cross(n,t);
    vec3 q=p-R*normalize(R*n)+depth*n;
    float h=localScrapeStroke(d,vec3(dot(q,t),dot(q,b),dot(q,n)),travel,radius,.38,.026);
    if(record && h>d){across=b;along=t;}
    d=h;
}
float stone(vec3 pos,bool record){
    vec3 p=pos-C;
    // Erode only inward so the analytic ellipsoid still bounds the blank.
    float d=(length(p/R)-1.)*R.y;
    float loss=.021*vnoise(p*5.7+2.)+.008*vnoise(p*19.);
    d=(d+loss)*.58;
    stroke(d,p,vec3(-.46,.69,.77),-.43,.089,.22,.29,record);
    stroke(d,p,vec3(-.11,.31,1),.25,.072,.23,.264,record);
    stroke(d,p,vec3(.38,.84,1),.32,.105,.25,.295,record);
    stroke(d,p,vec3(.84,.33,.86),-.53,.085,.14,.267,record);
    stroke(d,p,vec3(1,.65,.26),-.32,.098,.26,.25,record);
    stroke(d,p,vec3(1,.10,-.16),.51,.056,.18,.22,record);
    stroke(d,p,vec3(.65,1,-.26),.58,.108,.26,.31,record);
    stroke(d,p,vec3(-.12,1,.23),.31,.081,.30,.30,record);
    stroke(d,p,vec3(-.83,.76,.23),-.66,.096,.16,.28,record);
    stroke(d,p,vec3(-.35,.6,-.72),.42,.12,.23,.33,record);
    if(uView==2)d=max(d,-pos.z);
    return max(d,-pos.y-.3);
}
float map(vec3 p){return stone(p,false);}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    const float e=.00072;
    return normalize(k.xyy*map(p+k.xyy*e)+k.yyx*map(p+k.yyx*e)+k.yxy*map(p+k.yxy*e)+k.xxx*map(p+k.xxx*e));
}
float shadow(vec3 p,vec3 l){
    float s=1., t=.006;
    for(int i=0;i<48;i++){
        float h=map(p+l*t);
        s=min(s,9.*h/t);
        if(s<.001 || t>3.4)break;
        t+=max(.003,h);
    }
    return sat(s);
}
vec3 limestone(vec3 p,inout vec3 n,float pixel,out float polish){
    across=vec3(0);along=vec3(0);
    float d=stone(p,true);
    bool section=uView==2 && p.z<.0003;
    float fresh=section?1.:length(across);
    vec3 q=p*vec3(3.,6.,3.);
    float cloud=fbm(q);
    float bed=p.y+.26*p.x-.15*p.z+.108*cloud+.025*fbm(p*19.);
    float iron=smoothstep(.56,.79,fbm(vec3(p.x*4.,bed*33.,p.z*4.))+.18*(cloud-.45));
    float seam=exp(-abs(bed-.37)*180.)+.6*exp(-abs(bed-.395)*300.);
    vec4 sand=noised(p*92.),grain=noised(p*261.);
    float lod=1.-smoothstep(.002,.008,pixel);
    // Soluble pockets concentrate in porous beds.
    mat3 basis=mat3(.8,0.,.6,.36,.8,-.48,-.48,.6,.64);
    vec4 pore=noised(basis*p*83.+3.);
    pore.yzw=transpose(basis)*pore.yzw;
    float zone=smoothstep(.36,.76,fbm(vec3(5.*p.x,bed*19.,7.*p.z)));
    float holes=smoothstep(.81,1.,pore.x+.27*(grain.x-.5)*lod+.23*(zone-.54));
    vec3 slope=.08*sand.yzw+.105*grain.yzw*lod+.56*holes*pore.yzw+.14*noised(p*23.).yzw;
    float streak=0.;
    if(fresh>.5 && !section){
        vec2 uv=vec2(dot(p,along),dot(p,across));
        vec3 score=noised(uv*vec2(8.,238.));
        streak=(score.x-.5)*(.35+vnoise(uv*17.))+.4*(vnoise(uv*vec2(12.,380.))-.5)*lod;
        slope=slope*.57+across*score.z*.092*lod;
    }
    n=normalize(n+(slope-n*dot(slope,n))*(1.-smoothstep(.005,.018,pixel)));
    vec3 color=mix(vec3(.138,.076,.044),vec3(.51,.365,.21),cloud);
    color=mix(color,vec3(.68,.536,.39),fresh*.59);
    polish=fresh;
    return color*mix(vec3(1),vec3(.5,.29,.14),sat(iron+.43*seam))*
        (1.+.26*(sand.x-.5)+.36*lod*(grain.x-.5)+.116*streak-.72*holes);
}
vec3 render(vec2 uv){
    float a=TAU*fract(uTime/3.);
    float yaw=.43+.44*sin(a), pitch=.435-.117*cos(a);
    if(uView==1)pitch=.26;
    if(uView==2)yaw=2.85+.19*sin(a);
    bool closeUp=uCamMode==1||uView==3;
    vec3 target=(closeUp && uView==2)?vec3(0,.26,0):closeUp?vec3(.32,.545,.54):vec3(0,.115,0);
    vec3 eye=target+4.25*vec3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
    vec3 f=normalize(target-eye), x=normalize(cross(f,vec3(0,1,0))), y=cross(x,f);
    float scale=closeUp?.098:.253;
    vec3 ray=normalize(f+scale*(uv.x*x+uv.y*y));
    vec3 l=normalize(vec3(-.88,.83,.12));
    if(uLightMode==2)l=normalize(vec3(-1,.22,.26));
    if(uLightMode==3)l=normalize(vec3(.14,.58,-1));
    l.xz=rot2(uLightAzimuth+.26*cos(a))*l.xz;
    float floorT=(eye.y+.3)/max(.00001,-ray.y);
    vec3 o=(eye-C)/R,v=ray/R;
    float b=dot(o,v),h=b*b-dot(v,v)*(dot(o,o)-1.);
    float t=(-b-sqrt(max(h,0.)))/dot(v,v);
    bool hit=false;
    if(h>=0.)for(int i=0;i<280;i++){
        if(t>=floorT)break;
        float d=map(eye+t*ray);
        if(d<.00017){hit=true;break;}
        t+=d;
    }
    if(!hit)t=min(30.,floorT);
    vec3 p=eye+ray*t, N=hit?normalAt(p):vec3(0,1,0),n=N;
    float ao=1.,polish=0.;
    vec3 albedo;
    if(hit){
        float pixel=2.*scale*t/(uResolution.y*max(.08,-dot(ray,n)));
        albedo=limestone(p,n,pixel,polish);
        for(int j=1;j<=4;j++){
            float r=.014*sq(float(j));
            ao-=.13*sat(1.-1.6*map(p+r*N)/r);
        }
        ao*=.27+.73*smoothstep(-.34,-.05,p.y);
    }else{
        float gap=max(0.,map(p+.001*n));
        ao=.1+.9*(1.-exp(-gap*13.));
        albedo=vec3(.032,.044,.053)*(.82+.36*fbm(p.xz*2.)+.17*(vnoise(p.xz*135.)-.5));
    }
    float vis=shadow(p+.002*N,l);
    float direct=max(0.,dot(n,l))*vis;
    vec3 rim=normalize(vec3(.62,.5,-.84));
    vec3 diffuse=vec3(1.06,.915,.78)*direct+ao*(vec3(.116,.149,.205)*(.88+.68*n.y)
        +vec3(.34,.44,.59)*max(dot(rim,n),0.)+vec3(.145,.095,.057)*max(0.,-n.y));
    vec3 r=reflect(ray,n);
    float spec=pow(sat(dot(r,l)),mix(7.,19.,polish))*vis*.13+pow(sat(dot(r,rim)),13.)*.18;
    vec3 c=albedo*diffuse+ao*spec*vec3(.91,.94,1.)*(hit?1.:.06);
    c*=1.03/(1.+.21*dot(uv,uv));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return pow(max(c,0.),vec3(.454545));
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec2 delta=vec2(.45,.39)/uResolution.y;
    fragColor=vec4(.5*(render(uv+delta)+render(uv-delta)),1.);
}

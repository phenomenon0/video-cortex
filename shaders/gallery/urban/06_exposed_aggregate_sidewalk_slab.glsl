#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Hash Utilities
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;
const vec3 SLAB_HALF = vec3(0.68, 0.10, 0.68);
const float SLAB_TOP = 0.20;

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

vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float valueNoise2D(vec2 p) {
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
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * valueNoise2D(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}
float sdRoundedBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
float sdBox2D(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
float panelSDF(vec2 xz) {
    vec2 q = vec2(abs(xz.x) - 0.318, xz.y);
    return sdBox2D(q, vec2(0.248, 0.562), 0.014);
}
float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}
float G_SchlickGGX(float NoV, float k) {
    return NoV / (NoV * (1.0 - k) + k + 1e-6);
}
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// urban-lib-06-exposed-aggregate-sidewalk-slab | see credit.md
// Hoskins hashes, Narkowicz ACES fit, Quilez tetrahedral normals.
// Units: 600 mm. Water wash reveals rounded gravel below the screed plane.
float sat(float a){return clamp(a,0.,1.);}
float noise2(vec2 p){return valueNoise2D(p)-.5;}
vec4 cobble(vec2 p){
    vec2 uv=mat2(.96,.28,-.28,.96)*p*30.;
    uv+=.24*vec2(noise2(uv*1.36),noise2(uv*1.36+17.));
    vec2 base=floor(uv),f=uv-base;
    float a=9.,b=9.;
    vec2 id=base,delta=vec2(0.);
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 o=vec2(x,y);
        vec2 q=f-o-.07-.86*hash22(base+o);
        float r=dot(q,q);
        if(r<a){b=a;a=r;id=base+o;delta=q;}
        else b=min(b,r);
    }
    vec3 seed=hash32(id+37.);
    vec2 axis=vec2(cos(seed.z*PI),sin(seed.z*PI));
    float k=dot(delta,axis);
    float rim=.425+.32*seed.y-sqrt(a+.72*k*k);
    float gap=.5*(sqrt(b)-sqrt(a))-.024;
    float blend=max(.19-abs(rim-gap),0.);
    float edge=min(rim,gap)-blend*blend/.76;
    float h=smoothstep(0.,.135,edge)*(.0028+.0020*seed.z-.004*a+.002*k);
    return vec4(h,seed.xy,edge);
}
// Smaller particles emerge only in interstices left by the coarse fraction.
vec4 gravel(vec2 p){
    vec4 a=cobble(p);
    if(a.w<0.){
        vec4 b=cobble(p*2.48+vec2(2.54,3.71));
        float keep=1.-smoothstep(-.039,0.,a.w);
        b.x*=.51*keep;
        b.w=min(b.w,-2.3*a.w);
        if(b.x>a.x)return b;
    }
    return a;
}
float wash(vec2 p){
    return 1.-smoothstep(-.006,.003,panelSDF(p)+.0025*noise2(p*91.));
}
float joint(float x){
    float t=sqrt(x*x+.000003);
    return .014*(1.-smoothstep(.001,.018,t));
}
float solid(vec3 p){
    vec3 halfSize=SLAB_HALF;
    halfSize.xz+=(.1-p.y)*.012;
    float box=sdRoundedBox(p-vec3(0,.1,0),halfSize,.009);
    if(p.y<.177 || box>.018)return box;
    if(abs(p.x)<.022)return max(box,p.y-SLAB_TOP+joint(p.x));
    if(panelSDF(p.xz)>.006)return box;
    float w=wash(p.xz);
    return box+w*(.0059-gravel(p.xz).x-.0016*noise2(p.xz*225.));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00055;
    return normalize(k.xyy*solid(p+k.xyy*e)+k.yyx*solid(p+k.yyx*e)
                    +k.yxy*solid(p+k.yxy*e)+k.xxx*solid(p+k.xxx*e));
}
vec3 lithology(vec2 id,vec2 p){
    float t=id.x;
    vec3 c=t<.23?vec3(.047,.051,.053):t<.39?vec3(.18,.168,.146):
           t<.56?vec3(.37,.235,.121):t<.73?vec3(.49,.43,.34):
           t<.86?vec3(.17,.078,.043):vec3(.115,.131,.122);
    float v=fbm2(p*105.+id*39.);
    float line=abs(v-.44+.18*noise2(p*45.));
    return mix(c*(.48+.57*id.y+.65*v),vec3(.56,.52,.45),
               .23*smoothstep(.61,.92,id.y)*(1.-smoothstep(.006,.064,line)));
}
float shadow(vec3 p,vec3 l,bool floorHit){
    float shade=1.,t=floorHit?.002:.001;
    for(int i=0;i<40;i++){
        vec3 q=p+t*l;
        if(q.y>(floorHit?.38:.204))break;
        float d=floorHit?sdRoundedBox(q-vec3(0,.1,0),SLAB_HALF,.009):solid(q);
        shade=min(shade,4.6*d/t);
        if(shade<.01)break;
        t+=max(.00055,d*(floorHit?.95:.65));
    }
    return sat(shade);
}
vec3 render(vec2 coord){
    vec2 uv=(coord-.5*uResolution)/min(uResolution.y,uResolution.x*.75);
    bool closeUp=uCamMode==1;
    vec3 eye=closeUp?vec3(.40,.58,.90):vec3(1.69,2.19,2.86);
    vec3 aim=closeUp?vec3(.118,.196,.46):vec3(-.033,.006,.019);
    vec3 fw=normalize(aim-eye),rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 ray=normalize(fw*(closeUp?1.97:2.43)+uv.x*rt+uv.y*cross(rt,fw));
    float phase=6.2831853*fract(uTime/3.);
    float az=phase+1.1;
    float elev=.64+.24*sin(phase);
    if(uLightMode==2){az=.45+.75*sin(phase);elev=.24;}
    if(uLightMode==3){az=-1.95+.79*sin(phase);elev=.49;}
    vec3 l=normalize(vec3(cos(az),elev,sin(az)));
    float ground=-eye.y/ray.y;
    float t=(.201-eye.y)/ray.y;
    for(int i=0;i<95;i++){
        if(t>=ground)break;
        vec3 q=eye+t*ray;
        float d=solid(q);
        if(d<.00007)break;
        t+=d*(q.y>.176 && d<.02?.46:.93);
    }
    bool floorHit=t>=ground||solid(eye+ray*t)>.0002;
    vec3 p=eye+ray*(floorHit?ground:t);
    vec3 n=floorHit?vec3(0,1,0):normalAt(p);
    float sh=shadow(p+n*.00048,l,floorHit);
    vec3 key=vec3(1.48,1.30,1.10);
    vec3 sky=vec3(.26,.31,.39);
    if(floorHit){
        float d=max(0.,sdBox2D(p.xz,vec2(.681),.009));
        float ao=.13+.87*(1.-exp(-10.*d));
        vec3 slate=vec3(.048,.061,.077)*(.82+.39*fbm2(p.xz*6.)+.09*noise2(p.xz*240.));
        return slate*ao*(sky+.63*key*l.y*sh)*(.39+.83*exp(-.64*dot(p,p)));
    }
    bool top=p.y>.181 && max(abs(p.x),abs(p.z))<.675;
    vec2 s=top?p.xz:vec2(p.x+p.z,p.y);
    float fine=noise2(s*427.);
    float grain=fbm2(s*65.);
    float stain=fbm2(s*8.);
    float pores=smoothstep(.29,.48,noise2(s*105.)+.21*fine);
    float gritFine=noise2(s*1025.);
    float gritMid=noise2(s*658.+3.);
    float pits=smoothstep(.32,.49,noise2(s*320.)+.3*gritFine);
    float sweep=noise2(s*vec2(240.,8.)+stain*2.);
    vec3 c=vec3(.345,.323,.286)*(.53+.58*stain+.40*grain+.21*fine+.09*sweep);
    c*=1.+.31*gritFine+.28*gritMid-.53*pits;
    c*=1.-pores*(top?.34:.66);
    float w=top?wash(p.xz):0.;
    float stone=0.;
    float ao=.51+.49*smoothstep(0.,.085,p.y);
    if(w>0.){
        vec4 g=gravel(p.xz);
        stone=smoothstep(.008,.056,g.w)*w;
        c=mix(c,c*(.79+.46*gritMid+.28*fine),w);
        c=mix(c,lithology(g.yz,s)*(1.+.32*fine+.38*gritFine+.22*gritMid-.22*pits),stone);
        ao*=mix(1.,.59+.41*smoothstep(.0,.0038,g.x),w);
    }
    if(top)ao*=1.-joint(p.x)*36.;
    float wet=top?sat(uOpen):0.;
    c*=1.-wet*(.32+.24*w);
    vec3 grit=vec3(fine,noise2(s*310.+11.),noise2(s*415.+3.));
    grit+=vec3(gritFine,gritMid,noise2(s*882.));
    n=normalize(n+grit*(.135+.24*w-.255*stone+.19*pores)*(1.-.56*wet));
    float ndl=sat(dot(n,l)),ndv=sat(dot(n,-ray));
    vec3 h=normalize(l-ray);
    float rough=mix(.62-.21*stone+.08*fine,.27,wet);
    float k=(rough+1.)*(rough+1.)*.125;
    float spec=D_GGX(sat(dot(h,n)),rough*rough)*G_SchlickGGX(ndv,k)*G_SchlickGGX(ndl,k);
    spec*= (.037+.026*wet+.25*pow(sat(1.-dot(h,l)),5.))/(4.*max(.04,ndv));
    vec3 r=reflect(ray,n);
    float card=smoothstep(.77,.98,dot(r,normalize(vec3(-.5,.58,-.67))));
    vec3 bounce=sky*(.5+.5*n.y)+vec3(.042,.032,.022);
    return ao*(c*(bounce+key*sh*ndl)+key*sh*spec+vec3(.83,.91,1.)*card*(.006+.011*stone+.23*wet));
}
void main(){
    vec2 a=vec2(.16,.36),b=vec2(-.36,.16),p=gl_FragCoord.xy;
    vec3 c=.25*(render(p+a)+render(p-a)+render(p+b)+render(p-b));
    c=pow(acesFilm(c),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

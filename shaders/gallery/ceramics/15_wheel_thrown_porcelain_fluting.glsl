#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-15-wheel-thrown-porcelain-fluting
// Study 15: Wheel Thrown Porcelain Fluting (Qingbai Translucent Porcelain)
// Gracefully proportioned wheel-thrown white porcelain vase resting on a dark
// slate potter's wheelhead bat with concentric throwing rings. Twenty sweeping,
// subtly helical concave flutes are carved directly into the leather-hard thrown
// porcelain wall with spoon-arched top and bottom terminations, intersecting
// delicate horizontal helical wheel-throwing ribs. A translucent icy Qingbai
// celadon-porcelain glaze breaks thin and warm-ivory over every razor-crisp
// flute ridge while pooling thicker into luminous glacial-aqua valleys, paired
// with physical wall-thickness subsurface translucency that glows strongest
// through the thinned fluted troughs and delicate flared lip.
// uOpen (0..1) deepens the carved fluting channels and increases helical twist.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318530;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.02 + vec2(11.3, 19.7);
        a *= 0.5;
    }
    return s;
}

// Smooth polynomial blends in the style of Inigo Quilez.
// Cubic turning template, with tangents specified as dr/dy.
float arc(float y,float a,float b,float r,float s,float m,float n){
    float t=sat((y-a)/(b-a));
    return mix(r,s,t*t*(3.-2.*t))+(b-a)*t*(1.-t)*mix(m,-n,t);
}
float profile(float y){
    if(y<.124) return .263-.009*smoothstep(.065,.109,y);
    if(y<.16) return arc(y,.124,.16,.254,.29,0.,1.65);
    if(y<.53) return arc(y,.16,.53,.29,.535,1.65,0.);
    if(y<.91) return arc(y,.53,.91,.535,.398,0.,-.76);
    if(y<1.195) return arc(y,.91,1.195,.398,.212,-.76,0.);
    if(y<1.32) return arc(y,1.195,1.32,.212,.245,0.,.58);
    return arc(y,1.32,1.38,.245,.296,.58,.87);
}
float spin,phase,depth;
float angle(vec3 p){return atan(p.z,p.x+1e-8)+spin;}
// Tool enters and exits on a radius. The pressure varies from stroke to stroke.
vec3 carve(float a,float y){
    float k=(a+(.33+.33*depth)*(y-.6)+.018*sin(6.*y+2.*a)+.007*sin(7.*a))*20./TAU;
    float i=mod(floor(k),20.), u=fract(k)*2.-1.;
    float top=1.061+.015*sin(i*2.51)+.009*sin(4.71*i);
    float base=.205+.012*cos(2.2*i);
    float v=max(0.,max((y-top)/.075,(base-y)/.059));
    float d=1.-u*u-v*v;
    float scoop=smax(d-.055,0.,.055);
    return vec3((.029+.011*depth)*(.955+.045*cos(i*4.1))*scoop,scoop,u);
}
float throwMark(float y,float a){
    float h=y*92.-a+1.1*sin(y*17.)+.27*sin(3.*a+y*11.);
    return .00076*sin(h)+.00038*sin(1.6*h-.4*a+2.*sin(y*31.));
}
float pot(vec3 p){
    float r=length(p.xz),a=angle(p),y=clamp(p.y,.058,1.38);
    float body=profile(y)+.0018*sin(3.*a+4.*y)*smoothstep(.13,.45,y);
    vec3 f=carve(a,y);
    float rib=throwMark(y,a)*smoothstep(.12,.2,y);
    float outer=body-f.x+rib*(1.-smoothstep(.0,.45,f.y));
    float wall=.076-.012*smoothstep(.3,1.,y)-.038*smoothstep(1.115,1.24,y);
    float inner=body-wall+.6*rib;
    float hollow=smax(r-inner,.165-p.y,.056);
    float shell=max(r-outer,-hollow);
    float lip=p.y-1.38-.001*sin(3.*a);
    float foot=.058-p.y+.044*(1.-smoothstep(.186,.222,r));
    return smax(smax(shell,lip,.022),foot,.012);
}
float bat(vec3 p){
    float r=length(p.xz);
    return smax(r-.692,abs(p.y-.029)-.029,.009);
}
vec3 normalAt(vec3 p,bool vase){
    vec3 x=vec3(.00055,0,0),y=x.yxz,z=x.zyx;
    if(vase)return safeNorm(vec3(pot(p+x)-pot(p-x),pot(p+y)-pot(p-y),pot(p+z)-pot(p-z)));
    return safeNorm(vec3(bat(p+x)-bat(p-x),bat(p+y)-bat(p-y),bat(p+z)-bat(p-z)));
}
float card(vec3 ray,vec3 axis,vec2 size,float blur){
    vec3 x=normalize(cross(axis,vec3(0,1,0))),y=cross(x,axis);
    vec2 d=abs(vec2(dot(ray,x),dot(ray,y)))-size*dot(ray,axis);
    return 1.-smoothstep(-blur,blur,max(d.x,d.y));
}
float shadow(vec3 p,vec3 l){
    float t=.009,s=1.;
    for(int i=0;i<36;i++){
        vec3 q=p+t*l;
        if(q.y>1.39)break;
        float h=pot(q);
        s=min(s,3.3*h/t);
        if(s<.002)break;
        t+=max(.004,.38*h);
    }
    return smoothstep(0.,1.,s);
}
vec3 porcelain(vec3 p,vec3 n,vec3 v,vec3 l){
    float a=angle(p),y=p.y,r=length(p.xz);
    vec3 f=carve(a,y);
    float inside=smoothstep(.014,.024,profile(y)-r-f.x);
    float mouth=smoothstep(1.325,1.38,y);
    vec2 uv=rot2(spin)*p.xz+vec2(.32,1.1)*y;
    // Project onto a cylinder, wrapping the angular noise at the rear seam.
    vec2 surf=vec2(mod(a,TAU)*.47,y);
    float seam=smoothstep(.0,.08,min(surf.x,TAU*.47-surf.x));
    vec2 cut=vec2(f.z*7.,y*6.);
    float drag=(fbm2(cut*vec2(2.,1.))-.45)*smoothstep(.0,.36,f.y);
    float cloud=fbm2(uv*12.)+.88*drag;
    vec2 cells=surf*86.;
    vec2 id=floor(cells);
    vec2 delta=fract(cells)-.23-.54*vec2(hash12(id),hash12(id+23.));
    float spot=hash12(id+8.);
    float fleck=seam*smoothstep(.96,.998,spot)*(1.-smoothstep(.035,.18,length(delta)));
    float grain=seam*(fbm2(surf*170.)-.45);
    float wipe=.123+.002*sin(6.*a)+.006*(cloud-.5);
    float glaze=smoothstep(wipe-.002,wipe+.002,y);
    float pool=f.y*(1.-inside);
    float bead=exp(-sq((y-wipe-.006)/.007));
    float thick=(.29+.62*pool+.45*bead+.39*(cloud-.5)+.084*grain+.038*throwMark(y,a)*850.*(1.-pool)
                +.27*pool*smoothstep(.95,1.09,y)-.29*mouth-.26*(1.-smoothstep(.0,.22,pool))*smoothstep(.2,.32,y)*(1.-smoothstep(1.,1.14,y)));
    thick=max(.015,thick)*glaze;
    vec3 clay=vec3(.93,.855,.72)*mix(.68+.2*cloud,1.,glaze);
    vec3 pigment=clay*exp(-vec3(1.28,.51,.40)*thick)+vec3(.048,.115,.14)*thick;
    pigment*=1.+.11*grain+drag*.095;
    pigment=mix(pigment,vec3(.19,.084,.032),fleck*.51);
    // Integrate visibility over a fan of directions to soften self-shadows
    // cast by neighbouring arrises across the carved hollows.
    vec3 tangent=normalize(cross(l,vec3(0,1,0)));
    float sh=0.;
    for(int i=-2;i<=2;i++)
        sh+=.2*shadow(p+.004*n,normalize(l+.115*float(i)*tangent));
    float nl=dot(n,l);
    float ambient=.078+.041*n.y+.029*pool;
    float ao=mix(1.,.22+.78*smoothstep(1.19,1.38,y),inside)*mix(.23,1.,smoothstep(.056,.223,y));
    vec3 rim=normalize(vec3(.84,.48,-.76));
    vec3 light=vec3(.81,.93,1.05)*ambient+vec3(1.02,.99,.94)*sat((nl+.23)/1.23)*mix(.15,1.,sh)
              +vec3(.48,.61,.74)*sat(dot(n,rim));
    float thin=exp(-39.*(.076-.012*smoothstep(.3,1.,y)-.038*smoothstep(1.115,1.24,y)-f.x));
    vec3 trans=vec3(1.,.83,.56)*thin*(uLightMode==3?1.05:.085)*smoothstep(.13,.24,y);
    vec3 m=normalize(n+.062*(vec3(vnoise2(uv*50.),vnoise2(uv*58.),vnoise2(uv*95.))-.5)
                 +vec3(.85,.6,.21)*(.058*grain+.04*drag));
    vec3 ray=reflect(-v,m);
    float fres=.044+.46*pow(1.-sat(dot(m,v)),5.);
    vec3 env=vec3(.09,.11,.13)+vec3(6.,5.9,5.7)*card(ray,l,vec2(.21,.51),.095)*sh
       +vec3(3.2,4.,5.)*card(ray,rim,vec2(.18,.85),.09)
       +vec3(1.1)*card(ray,normalize(vec3(-.32,.38,1.)),vec2(.05,.55),.045);
    return ao*(pigment*light+trans+fres*env*glaze);
}
vec3 scene(vec2 offset){
    float lift=.36+.10*cos(phase);
    vec3 target=vec3(0,.603,0);
    vec3 eye=target+4.25*vec3(0,sin(lift),cos(lift));
    float lens=4.07;
    if(uCamMode==1){eye=vec3(.44,1.39,1.8);target=vec3(.065,.974,.31);lens=6.25;}
    vec3 fw=normalize(target-eye),rt=normalize(cross(fw,vec3(0,1,0)));
    vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/min(uResolution.y,uResolution.x*.75);
    vec3 rd=normalize(lens*fw+uv.x*rt+uv.y*cross(rt,fw));
    vec3 l=normalize(uLightMode==2?vec3(1.,.24,.08):uLightMode==3?vec3(-.34,.58,-1.):vec3(-1.,.82,.57));
    float floorT=-eye.y/min(-.001,rd.y);
    float t=max(max(0.,length(eye-target)-1.06),(eye.y-1.382)/max(.001,-rd.y)),prev=t;
    for(int i=0;i<248;i++){
        if(t>min(floorT,length(eye-target)+1.06)) break;
        vec3 p=eye+t*rd;
        float h=pot(p),b=bat(p),d=min(h,b);
        if(d<.00018){
            if(d<0.){
                for(int j=0;j<6;j++){
                    float mid=(prev+t)*.5;
                    vec3 q=eye+rd*mid;
                    if(min(pot(q),bat(q))<0.)t=mid;else prev=mid;
                }
                p=eye+t*rd;
            }
            vec3 n=normalAt(p,h<b);
            if(h<b)return porcelain(p,n,-rd,l);
            float r=length(p.xz);
            vec2 q=rot2(spin)*p.xz;
            float guide=exp(-sq((r-.39)/.004))+exp(-sq((r-.53)/.004))+exp(-sq((r-.63)/.004));
            float slip=smoothstep(.47,.76,fbm2(q*9.))*smoothstep(.0,.28,.64-r);
            float mark=vnoise2(vec2(310.*r,4.*q.x))+.44*vnoise2(270.*q);
            vec3 slate=vec3(.043,.053,.058)*(.55+.47*fbm2(q*60.)+.28*mark-.45*guide)+.045*slip;
            return slate*(.24+sat(dot(l,n))*shadow(p+.006*n,l)+.45*sat(n.y))*(.2+.8*smoothstep(.26,.42,r));
        }
        prev=t;
        t+=min(.18,min(.46*h,.88*b));
    }
    vec3 p=eye+floorT*rd;
    float r=length(p.xz);
    float grit=fbm2(p.xz*4.)+.33*fbm2(p.xz*92.);
    // Project the belly and shoulder onto the work surface under a broad source.
    vec2 axis=normalize(l.xz);
    float along=-dot(axis,p.xz);
    float side=dot(vec2(-axis.y,axis.x),p.xz);
    float stretch=length(l.xz)/l.y;
    float s=smoothstep(.24,.93,length(vec2(side,(along-.56*stretch)/sqrt(1.+stretch*stretch))));
    vec3 ground=vec3(.105,.084,.067)*(.61+.54*grit)*(.35+.65*s)*smoothstep(.65,.81,r);
    return mix(ground+.005,vec3(.024,.022,.021),smoothstep(1.,5.,r))*(1.-.28*dot(uv,uv));
}
// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
void main(){
    phase=TAU*fract(uTime/3.);
    spin=.47*sin(phase);
    depth=sat(uOpen);
    vec3 c=.5*(scene(vec2(.23,.19))+scene(vec2(-.23,-.19)));
    c=pow(acesToneMap(c*.94),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(c,1.);
}

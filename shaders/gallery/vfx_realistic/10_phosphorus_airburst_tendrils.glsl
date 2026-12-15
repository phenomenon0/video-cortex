#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;


// 10 Phosphorus airburst tendrils | telephoto night study
// Original helpers retained: David Hoskins hash, Jorge Jimenez IGN,
// Krzysztof Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md and credit.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-realistic-lib-10-phosphorus-airburst-tendrils
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float ign(vec2 fragCoord) {
    vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
    return fract(magic.z * fract(dot(fragCoord, magic.xy)));
}

float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);

    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);

    return mix(nxy0, nxy1, u.z);
}

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash13(vec3(i, 0.0));
    float b = hash13(vec3(i + vec2(1.0, 0.0), 0.0));
    float c = hash13(vec3(i + vec2(0.0, 1.0), 0.0));
    float d = hash13(vec3(i + vec2(1.0, 1.0), 0.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

const mat3 OCT_ROT = mat3(
     0.00,  0.80,  0.60,
    -0.80,  0.36, -0.48,
    -0.60, -0.48,  0.64
);


vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}


// Ordered from the far side to the near side. xy sets the projected
// spread, z is depth, w controls mass and persistence of each wake.
const vec4 jets[18]=vec4[](
 vec4(-.60,.49,-.93,.56),vec4(.32,.61,-.82,.48),
 vec4(-.92,-.23,-.76,.51),vec4(.79,-.31,-.68,.64),
 vec4(-.13,1.06,-.64,.76),vec4(1.42,.36,-.49,.82),
 vec4(-1.33,.30,-.31,.95),vec4(.94,.99,-.17,.67),
 vec4(-.87,.85,-.12,1.16),vec4(.36,.87,.09,.87),
 vec4(-1.22,-.36,.16,.76),vec4(1.28,-.10,.25,1.12),
 vec4(.75,.73,.39,1.19),vec4(-.69,.021,.47,1.06),
 vec4(.49,-.36,.58,.95),vec4(-.26,-.53,.71,1.18),
 vec4(.74,.19,.84,.58),vec4(-.32,.36,.93,.68));
float sq(float x){return x*x;}
float spread(float t){return 1.-exp(-1.28*t);}
vec2 arc(vec2 v,float t){
    float f=spread(t);
    return v*f-vec2(0.,.245*(t-f/1.28));
}
vec2 wind(float t){return vec2(.063,.037)*t;}
vec2 path(vec2 v,float t,float age){return arc(v,t)+wind(age-t);}
float eddies(vec3 p){
    vec3 w=vec3(noise3D(p),noise3D(p+15.7),noise3D(p+29.2))-.5;
    p+=1.34*w;
    float a=.55,f=0.;
    for(int i=0;i<5;i++){
        float n=noise3D(p);
        f+=a*(n-.29*abs(2.*n-1.));
        p=OCT_ROT*p*2.08+7.13;
        a*=.52;
    }
    return f-.37;
}
float field(vec3 q,vec3 p,float scale){
    return smoothstep(-.31,.34,.80-length(q)+2.12*eddies(p*scale));
}
vec3 key;
float px,emission;
void plume(inout vec3 col, vec2 p,vec2 rel,float z,float r,float age,float fade,float heat,bool core){
    if(length(rel)>r*1.86)return;
    vec3 sum=vec3(0.);
    float tr=1.;
    float scale=core?13.:24.;
    vec3 cell=vec3(p-wind(age),z);
    float chord=sqrt(max(0.,3.46-dot(rel,rel)/(r*r)));
    float dt=2.*chord/22.;
    for(int i=0;i<22;i++){
        float h=chord-(float(i)+.5)*dt;
        vec3 q=vec3(rel/r,h);

        vec3 x=cell+vec3(0,0,h*r);
        float d=field(q,x,scale);
        if(d<.001)continue;
        float sh=field(q+.32*key,x+.32*r*key,scale)*1.75+
                 field(q+.8*key,x+.8*r*key,scale)*2.3;
        vec3 light=vec3(.008,.013,.024)+vec3(.46,.53,.62)*exp(-sh*1.19);
        light+=emission*heat*vec3(1.,.51,.21)*(.19+.81*exp(-.62*sh));
        float a=1.-exp(-d*dt*3.1*fade);
        sum+=a*tr*light;
        tr*=1.-a;
        if(tr<.02)break;
    }
    col=col*tr+sum;
}
float distLine(vec2 p,vec2 v){
    return length(p-v*clamp(dot(p,v)/max(.0000001,dot(v,v)),0.,1.));
}
void event(inout vec3 col,vec2 p,float age){
    float fade=smoothstep(0.,.21,age)*(1.-smoothstep(1.74,3.55,age));
    if(fade<=0.)return;
    float flash=exp(-age*3.8)*smoothstep(0.,.13,age);
    col+=emission*vec3(1.,.53,.26)*flash*1.7*exp(-length(p)*5.);
    for(int i=0;i<18;i++){
        // Small cooling flakes turn edge-on and fall out of the lit volume.
        vec3 flake=hash33(vec3(7.4,float(i),13.2));
        vec2 chip=arc((flake.xy-.5)*vec2(2.48,1.46),age);
        vec2 delta=p-chip;
        if(length(delta)<.027){
            float angle=flake.x*6.28+age*(3.+flake.z*6.);
            vec2 axis=vec2(cos(angle),sin(angle));
            vec2 local=vec2(dot(axis,delta),dot(vec2(-axis.y,axis.x),delta));
            float size=.004+.009*flake.z;
            float roll=sin(angle*1.7);
            float edge=max(abs(local.x)-size,abs(local.y+.22*local.x)-size*(.09+.34*abs(roll))*(1.-.48*local.x/size));
            vec3 glint=vec3(.003,.004,.006)+emission*vec3(.34,.12,.025)*sq(max(0.,roll))*exp(-age);
            col=mix(col,glint,(1.-smoothstep(-px,px,edge))*fade*(1.-smoothstep(1.6,2.46,age)));
        }
        if(i==9){
            vec2 c=wind(age);
            plume(col,p,p-c,0.,.052+.121*spread(age)+age*.029,age,fade,flash*12.+.026,true);
        }
        vec4 jet=jets[i];
        vec2 v=jet.xy;
        vec2 tip=arc(v,age);
        vec2 off=p-tip;
        float d=length(off);
        float seed=float(i)+4.3;
        float life=1.-smoothstep(1.45+.46*jet.w,2.62+.33*jet.w,age);
        float power=fade*life*jet.w*(.89+.11*sin(14.*age+seed*12.));
        // Integrate overlapping deposits instead of choosing a single
        // nearest branch at a fold. Width grows after the tip passes.
        float weight=0.,depth=0.,width=0.;
        vec2 radial=vec2(0.);
        vec2 a=wind(age);
        float za=0.;
        for(int j=1;j<=32;j++){
            float end=min(age,float(j)*.116);
            float begin=float(j-1)*.116;
            if(begin>=age)break;
            float old=age-end;
            float f=spread(end);
            vec3 coord=vec3(arc(v,end)-wind(end),jet.z*f);
            vec2 shear=vec2(noise3D(coord*6.3),noise3D(coord*6.3+12.))-.5;
            vec2 b=coord.xy+wind(age)+shear*.098*old*smoothstep(0.,.21,end);
            vec2 ab=b-a;
            float k=clamp(dot(p-a,ab)/max(dot(ab,ab),1.e-8),0.,1.);
            float lag=age-mix(begin,end,k);
            float r=(.012+.052*lag)*jet.w;
            vec2 delta=p-a-k*ab;
            float q2=dot(delta,delta)/(r*r);
            if(q2<5.){
                // Gaussian line integral, with a soft end cap on each side.
                float len=length(ab);
                float along=dot(p-a,ab)/max(len,.000001);
                float perp=max(0.,dot(p-a,p-a)-along*along);
                float mass=smoothstep(-1.35,1.35,along/r)-smoothstep(-1.35,1.35,(along-len)/r);
                float w=mass*exp(-1.28*perp/(r*r))*(1.-smoothstep(3.,5.,q2));
                weight+=w;
                radial+=w*delta/r;
                depth+=w*mix(za,coord.z,k);
                width+=w*r;
            }
            a=b;za=coord.z;
        }
        if(weight>.0001){
            float r=width/weight;
            float edge=smoothstep(.0001,.065,weight);
            float hot=power*.004/(.00145+d*d)+flash*2.;
            plume(col,p,radial*r/weight,depth/weight,r,age,fade*edge/(1.+45.*r*r),hot,false);
        }
        if(d<.64 && power>0. && emission>0.){
            vec2 vel=1.28*v*exp(-1.28*age)-vec2(0.,.245*spread(age));
            float l=distLine(off,-.042*vel);
            float size=.0085*jet.w+.35*px;
            vec3 fire=vec3(6.,5.,3.5)*exp(-sq(l/size));
            fire+=vec3(1.,.42,.105)*(1.45*exp(-34.*d)+.072*exp(-8.*d));
            if(d<.52){
                for(int j=0;j<21;j++){
                    vec3 rnd=hash33(vec3(seed,float(j),5.37));
                    float lifetime=.24+.30*rnd.z;
                    float f=fract(rnd.x+age/lifetime);
                    float lag=f*lifetime;
                    float birth=age-lag;
                    if(birth<0.)continue;
                    vec2 kick=(rnd.yz-.5)*.53;
                    vec2 drift=.62*(1.28*v*exp(-1.28*birth)-vec2(0.,.245*spread(birth)))+kick;
                    vec2 pos=arc(v,birth)+drift*(1.-exp(-4.*lag))*.25;
                    pos.y-=.42*lag*lag;
                    vec2 streak=(drift*exp(-4.*lag)-vec2(0.,.84*lag))*(.017+.042*rnd.y);
                    float k=clamp(dot(pos-p,streak)/max(1.e-8,dot(streak,streak)),0.,1.);
                    float ds=length(p-pos+k*streak);
                    float width=(.0006+.001*rnd.x)*(1.-.54*k)+.39*px;
                    float spark=exp(-sq(ds/width))+.135*exp(-sq(ds/.005));
                    fire+=vec3(2.9,1.05,.22)*spark*smoothstep(0.,.09,f)*sq(1.-f)*(1.-.78*k)*smoothstep(0.,.08,birth);
                }
            }
            col+=fire*power*emission;
        }
    }
}
void main(){
    float t=fract((3.*fract(uTime*(1./3.))+.36+.15*uOpen)/3.)*3.;
    float span=uCamMode==1?1.01:2.35;
    px=span/min(uResolution.x,uResolution.y);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    p+=uCamMode==1?vec2(.789,.262):vec2(0.,-.052);
    key=normalize(uLightMode==2?vec3(-1.,.14,.05):uLightMode==3?vec3(.17,.36,-1.):vec3(.52,.84,.34));
    emission=uLightMode==1?0.:uLightMode==0?1.:.58;
    float cloud=eddies(vec3(p*vec2(1.2,2.),7.));
    vec3 col=mix(vec3(.002,.004,.009),vec3(.017,.033,.061),clamp(.4-.28*p.y+.15*p.x+cloud,0.,1.));
    event(col,p,t+3.);
    event(col,p,t);
    col=acesFilm(col);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(col*.977,vec3(1./2.2))+(ign(gl_FragCoord.xy)-.5)/255.,1.);
}

#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Quadratic smin/smax, tetrahedral SDF normals, clearance-to-travel soft shadows,
// and ellipsoid primitive adapted from Inigo Quilez.
// ACES Filmic tone mapping curve adapted from Krzysztof Narkowicz.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-20-lotus-receptacle-and-embedded-nutlets
//
// Lotus Receptacle & Embedded Nutlets (Nelumbo nucifera)
// ======================================================
// Inverted-conical spongy Nelumbo nucifera torus with fluted longitudinal vascular ribs,
// tubercle-studded curved aquatic peduncle, 19 concentric alveolar sockets (1 center +
// 6 inner + 12 outer) with raised porous aerenchyma collars, 18 recessed ovoid nutlets
// with pointed apical stylar beaks showing clear annular clearance gaps, and 1 empty
// outer socket revealing deep spongy cavity geometry.
//
// Standard Uniforms (renders a complete hero frame with uResolution alone):
//   uResolution - viewport dimensions in pixels
//   uTime       - elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
//   uOpen       - 0.0 = intact receptacle; 1.0 = longitudinal botanical half-section
//   uLightMode  - 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit SSS
//   uCamMode    - 0 = Hero 3/4 framing, 1 = ~2.5x Macro alveolar sockets & nutlets close-up

precision highp float;
precision highp int;

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;
out vec4 fragColor;
const float TAU=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float sm(float a,float b,float k){return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));}
float hash(vec3 p){
    p=fract(.1031*p);p+=dot(p,p.zyx+31.32);
    return fract((p.x+p.y)*p.z);
}
float noise3(vec3 p){
    vec3 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    vec3 x=vec3(1,0,0),y=x.yxz,z=x.zyx;
    return mix(mix(mix(hash(i),hash(i+x),f.x),mix(hash(i+y),hash(i+y+x),f.x),f.y),
               mix(mix(hash(i+z),hash(i+z+x),f.x),mix(hash(i+z+y),hash(i+1.),f.x),f.y),f.z);
}
// Planar growing points, carpel scale and final crown height
const vec4 sites[19]=vec4[19](
 vec4(-.033,.0,1.05,.044),
 vec4(.306,.0,1.01,.031),vec4(.157,.297,1.04,.052),
 vec4(-.176,.322,.95,.038),vec4(-.372,.0,1.05,.014),
 vec4(-.192,-.286,.97,.061),vec4(.122,-.301,1.08,.039),
 vec4(.663,.0,1.05,.0),vec4(.551,.323,.96,.064),
 vec4(.322,.598,1.02,.023),vec4(-.035,.628,1.03,.055),
 vec4(-.363,.582,.94,.018),vec4(-.586,.323,1.04,.045),
 vec4(-.692,-.011,.91,.035),vec4(-.551,-.342,1.07,.059),
 vec4(-.279,-.609,.97,.024),vec4(.049,-.656,1.06,.038),
 vec4(.377,-.551,.93,.012),vec4(.570,-.289,1.01,.052));
float section;
struct Sample {float d,seed,pit,h,id;vec3 q;};
Sample field(vec3 p){
    float y=p.y;
    float bend=max(0.,-y-.53);
    vec2 x=p.xz-vec2(.19*bend*bend,-.13*bend);
    float r=length(x),a=atan(x.y,x.x+1e-7);
    float wave=sin(5.*a+2.*y)+.7*sin(8.*a-3.*y)+.6*cos(13.*a+1.);
    float ribs=sin(18.*a+wave+3.*y)+.6*cos(27.*a-wave);
    float rr=r-smoothstep(.07,.56,r)*(.012*wave+.005*ribs+.022*sin(3.*a+.7));
    float bump=noise3(vec3(x*69.,y*29.));
    float stalk=max(y+.79,r-.068-.0008*ribs-.011*smoothstep(.73,.97,bump));
    float base=(-y-1.01+.77*rr+.14*rr*rr)*.69;
    float side=(rr-.94-.23*y)*.91;
    float h=y+.063*r*r-.015*sin(7.*x.x+2.*x.y)-.011*sin(11.*x.y-3.*x.x);
    float pit=2.,seed=2.,id=-1.,collar=0.;
    vec3 q=vec3(0);
    if(y>-.55 && r<1.15){
        vec2 pos=x/(1.+.27*clamp(h,-.36,.1));
        float best=10.;
        pos+=.0038*vec2(sin(24.*pos.y+7.*pos.x),cos(26.*pos.x-11.*pos.y));
        float swelling=0.;
        for(int i=0;i<19;i++){
            vec2 v=pos-sites[i].xy;
            float dist=dot(v,v)/sq(sites[i].z);
            if(dist<.061){
                float dr=sqrt(dist);
                swelling+=.019*exp(-sq((dr-.139)/.046));
            }
            if(dist<best){best=dist;id=float(i);}
        }
        vec4 s=sites[int(id)];
        vec2 v=(pos-s.xy)/s.z;

        float z=h/s.z;

        pit=(length(vec3(v,min(0.,z+.131)))-.124)*s.z;
        collar=swelling;
        float ry=(.255+s.w)*.5;
        q=vec3(v.x,z+.255-ry,v.y);
        if(id!=7.){
            float egg=(length(q/vec3(.108,ry,.108))-1.)*.103;
            vec3 tip=q-vec3(.006*sin(id),ry,.004*cos(id));
            float beak=length(tip-vec3(.29*sin(id),1.,.26*cos(id))*clamp(tip.y,0.,.013+.005*sin(id*4.)))-.012+.008*sat(tip.y/.016);
            seed=sm(egg,beak,.009)*s.z;
        }
    }
    float head=-sm(-base,-side,.136);
    head=-sm(-head,collar-h,.092);
    head=-sm(-head,pit,.022);

    float body=sm(head,stalk,.113);
    // Ease the section out below the head so the peduncle stays whole.
    body=max(body,p.z-section-.22*smoothstep(.88,1.075,-y));
    seed=max(seed,p.z-section);
    return Sample(min(seed,body),seed,pit,h,id,q);
}
float dist(vec3 p){return field(p).d;}
vec3 normal(vec3 p){
    vec2 k=vec2(1,-1);float e=.0011;
    return normalize(k.xyy*dist(p+e*k.xyy)+k.yyx*dist(p+e*k.yyx)+k.yxy*dist(p+e*k.yxy)+k.xxx*dist(p+e*k.xxx));
}
float shadow(vec3 p,vec3 l){
    float t=.006,v=1.;
    for(int i=0;i<36;i++){
        float d=dist(p+t*l);
        v=min(v,5.*d/t);
        if(d<.0003||t>.85)break;
        t+=max(.005,d*.68);
    }
    return smoothstep(0.,1.,v);
}
vec3 pond(vec2 p){
    vec3 q=vec3(p*3.,3.14);
    float haze=noise3(q)+.31*noise3(q*2.7);
    vec3 c=mix(vec3(.002,.009,.012),vec3(.075,.12,.043),smoothstep(.24,1.3,haze+.38*p.y));
    for(int i=0;i<24;i++){
        vec3 k=vec3(float(i),1,3);
        vec2 t=vec2(hash(k),hash(k+2.))-.5;
        float d=length(p-t*vec2(1.65,1.15));
        c+=vec3(.17,.20,.131)*sq(hash(k+1.))*(1.-smoothstep(.016,.105,d));
    }
    return c;
}
vec3 shade(vec3 p,vec3 eye){
    Sample f=field(p);
    vec3 n=normal(p);
    bool nut=f.seed<=f.d+.00001;
    float grain=noise3(p*216.);
    float pore=noise3(p*128.+grain*.57);
    float freckle=smoothstep(.69,.91,pore);
    float fold=noise3(vec3(p.xz*46.,p.y*17.));
    float strand=noise3(vec3(p.xz*155.,p.y*10.));
    float stain=.55*noise3(p*7.)+.3*noise3(p*27.)+.15*grain;
    float lip=exp(-sq(f.pit/.052))*smoothstep(-.08,.01,f.h);
    float depth=sat(-f.h*7.)*(1.-smoothstep(.0,.038,abs(f.pit)));
    vec3 albedo=mix(vec3(.035,.092,.031),vec3(.385,.379,.082),sat(1.49*stain-.19+.63*f.h+.28*lip+.27*(fold-.5)));
    float rind=smoothstep(.045,.19,-f.h);
    float dry=smoothstep(.59,.82,stain+.28*lip+.15*(pore-.5));
    albedo=mix(albedo,vec3(.27,.095,.017),dry*.78);
    albedo*=1.+.35*(grain-.5)+rind*.58*(strand-.5)-.45*freckle;
    if(nut){
        albedo=mix(vec3(.031,.018,.006),vec3(.155,.213,.027),.5+.45*sin(f.id*3.72));
        albedo*=.46+.78*stain+.29*strand;
        albedo+=vec3(.038,.031,.007)*smoothstep(.64,.91,pore);
        float scar=length(f.q.xz-vec2(.006*sin(f.id),.004*cos(f.id)));
        albedo=mix(vec3(.154,.078,.019)*(.4+grain),albedo,smoothstep(.019,.029,scar+.008*(fold-.5)));
        albedo=mix(vec3(.038,.012,.004),albedo,smoothstep(.013,.021,scar));
    }
    float cut=p.z-section-.22*smoothstep(.88,1.075,-p.y);
    if(abs(cut)<.00072 && n.z>.35){
        depth=0.;
        float fan=p.x/max(.21,1.27+p.y);
        float ray=noise3(vec3(78.*fan,5.*p.y,9.));
        float cell=noise3(vec3(97.*p.x,65.*p.y,4.)+.43*grain);
        // Pith voids elongate along the fan of vascular bundles.
        vec2 tissue=vec2(47.*mix(p.x,fan,.46),33.*p.y+5.*abs(p.x))+.26*vec2(cell,ray);
        vec2 edge=vec2(1.);
        float md=2.;
        for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
            vec2 g=vec2(i,j),u=floor(tissue)+g;
            vec2 v=g+.15+.7*vec2(hash(vec3(u,9)),hash(vec3(u,12)))-fract(tissue);
            if(dot(v,v)<md){md=dot(v,v);edge=v;}
        }
        float poreWall=1.-smoothstep(.11,.42,sqrt(md)+.19*(ray-.4)+.1*(grain-.5));
        float coat=length(f.q/vec3(.108,.5*(.255+sites[int(max(0.,f.id))].w),.108));
        albedo=mix(vec3(.56,.44,.25),vec3(.135,.081,.03),poreWall);
        albedo*=(.62+.45*grain)*(.72+.5*ray)*(.73+.4*cell);
        if(!nut)n=normalize(n+vec3(-edge*2.6*poreWall,0.));
        if(nut){
            vec3 kernel=mix(vec3(.92,.8,.5),vec3(.46,.274,.073),smoothstep(.68,.92,coat));
            float seam=f.q.x+.013*sin(19.*f.q.y+f.id);
            float germ=length(vec2(seam/.014,(f.q.y+.019)/.076));
            kernel=mix(kernel,vec3(.207,.252,.035),1.-smoothstep(.67,1.1,germ+.18*grain));
            kernel*=1.-.25*exp(-sq(seam/.0021));
            albedo=mix(kernel,vec3(.078,.026,.007),smoothstep(.87,.904,coat))*(.86+.26*grain);
        }
    }
    vec3 l=normalize(vec3(-.84,.65,-.34));
    if(uLightMode==2)l=normalize(vec3(.96,.14,.27));
    if(uLightMode==3)l=normalize(vec3(.19,.25,-1.));
    l=normalize(l+vec3(0,0,.85*uOpen));
    float sh=shadow(p+.003*n,l);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float t=.012*float(i*i);
        ao-=.22*sat(1.-dist(p+n*t)/t);
    }
    ao*=1.-.7*depth;
    vec3 bump=vec3(grain,noise3(p*211.+16.),noise3(p*204.-8.))-.5;
    n=normalize(n+(nut?.062:.24)*bump);
    vec3 key=vec3(1.36,1.21,.95)*sh;
    float spec=pow(sat(dot(n,normalize(l+eye))),nut?105.:34.);
    float rim=pow(1.-sat(dot(n,eye)),3.);
    vec3 c=albedo*(vec3(.235,.278,.289)*(.87+.22*n.y+.4*n.z)*ao*ao+key*sat(dot(n,l)+.11));
    c+=key*spec*(nut?.29:.064)+vec3(.12,.16,.108)*rim*ao;
    float glow=sat(1.-dot(n,eye));
    c+=vec3(.37,.24,.041)*pow(glow,2.4)*sat(dot(n,l)+.45)*ao*(nut?.14:1.)*(uLightMode==3?3.:1.);
    return c;
}
vec3 render(vec2 pixel){
    section=1.3*(1.-smoothstep(0.,1.,uOpen));
    float phase=TAU*fract(uTime/3.)-2.513274;
    float az=.18+.39*sin(phase),el=.596+.112*cos(phase)-.25*uOpen;
    vec3 eye=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 right=vec3(cos(az),0,-sin(az)),up=cross(eye,right);
    float tilt=.153+.026*sin(phase);
    right=right*cos(tilt)+up*sin(tilt);up=cross(eye,right);
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(.40,-.025,.117-.22*uOpen):vec3(0,-.272,0);
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    vec3 ro=target+eye*3.+(uv.x*right+uv.y*up)*(macro?.814:1.84);
    float t=1.85,prev=t;
    vec3 col=pond(uv+eye.xy*.15);
    for(int i=0;i<328;i++){
        vec3 p=ro-t*eye;
        float d=dist(p);
        if(d<.00044){
            if(d<0.){
                for(int j=0;j<5;j++){
                    float m=.5*(prev+t);
                    if(dist(ro-eye*m)<0.)t=m;else prev=m;
                }
                p=ro-t*eye;
            }
            col=shade(p,eye);break;
        }
        prev=t;
        t+=.56*d;
        if(t>5.)break;
    }
    col*=1.-.43*dot(uv,uv);
    col=pow(clamp(col*(2.51*col+.03)/(col*(2.43*col+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)col=vec3(dot(col,vec3(.299,.587,.114)));
    return col;
}
void main(){
    vec2 d=vec2(.246,.187);
    fragColor=vec4(.5*(render(gl_FragCoord.xy+d)+render(gl_FragCoord.xy-d)),1.);
}

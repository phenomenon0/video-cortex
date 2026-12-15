#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Wet-to-dry sand capillary fringe | tidal section
// Hoskins hash, Quilez cellular noise and Narkowicz ACES fit.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-granular-lib-02-wet-to-dry-sand-capillary-fringe
const vec2 extent=vec2(1.32,.86);
float phase,level;
float sq(float a){return a*a;}
float sat(float x){return clamp(x,0.,1.);}
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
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

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float noise2(vec2 p){return vnoise2(p)-.5;}
float terrain(vec2 p){
    float x=p.x+.12*sin(3.6*p.y+1.)+.08*noise2(p*2.);
    float coast=.175+.22*(p.x+1.32)+.23*smoothstep(-.8,1.18,x);
    vec2 q=vec2(p.x-.31*p.y,p.y);
    float drift=noise2(q*vec2(3.,1.5));
    q.x+=.17*drift+.062*noise2(5.*q);
    float crest=1.-sqrt(.032+sq(noise2(q*vec2(5.,1.9)+6.)*2.1));
    return coast+.058*drift+.03*noise2(6.*p)+.012*noise2(14.*p)
        +.005*noise2(32.*p)+smoothstep(-.49,.35,x)*(.091*crest-.046);
}
float sea(vec2 p){
    vec2 drift=vec2(cos(phase),sin(phase));
    vec2 q=p+vec2(.047*sin(6.*p.y+phase),.029*cos(7.*p.x-phase));
    float swell=sin(12.*q.x+3.*q.y-2.*phase+2.*noise2(p*4.));
    float chop=noise2(q*vec2(12.,7.)+drift)+.48*noise2(q*vec2(24.,16.)-drift.yx);
    float wind=noise2(q*vec2(47.,30.)+.53*drift)+.4*noise2(p*83.-drift*.42);
    return level+.004*swell+.009*chop+.0015*wind;
}
vec3 slope(vec2 q,bool water){
    vec2 e=vec2(.002,0);
    float x=water?sea(q+e)-sea(q-e):terrain(q+e)-terrain(q-e);
    float z=water?sea(q+e.yx)-sea(q-e.yx):terrain(q+e.yx)-terrain(q-e.yx);
    return normalize(vec3(-x,.004,-z));
}
// Rounded grain centres, recessed pores and a mixed matrix of smaller fragments.
vec4 grains(vec2 p){
    vec2 b=floor(p),f=p-b;
    float best=9.,second=9.,id=0.;
    vec2 r=vec2(0.);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 g=vec2(i,j);
        vec3 v=hash33(vec3(b+g,17.));
        vec2 d=f-g-.1-.8*v.xy;
        float k=dot(d,d);
        if(k<best){second=best;best=k;r=d;id=v.z;}
        else second=min(second,k);
    }
    return vec4(r,id,smoothstep(0.,.29,second-best));
}
vec3 light;
vec3 sediment(vec3 p,vec3 n,vec3 eye,bool side){
    vec2 q=side?(n.z>.5?p.xy:p.zy):p.xz;
    float lens=noise2(p.xz*2.8)+.35*noise2(p.xz*9.);
    float s=p.y-.14*p.x-.095*lens-.024*noise2(p.xz*12.);
    float fines=noise2(vec2(2.*p.x+p.z,s*18.))+.36*noise2(vec2(p.x-p.z,s*65.));
    float seam=smoothstep(.11,.49,fines);
    float foreset=s+.025*noise2(vec2(s*7.,p.x*3.+p.z))-.057*p.x;
    float lamina=noise2(vec2(foreset*120.,p.x+p.z))*.42+noise2(vec2(foreset*37.,p.x-p.z));
    float iron=smoothstep(.23,.49,lamina+.14*lens);

    vec4 g=grains(q*148.);
    vec4 m=grains(q*317.+42.);
    float rise=.145+.105*fines+.056*lens+.026*noise2(q*33.)+.018*(g.z-.5);
    float head=p.y-level+.047*(cos(phase-2.4)-.7*cos(phase-3.12));
    // Pore response lags free water, but immersion always saturates the grains.
    float damp=1.-smoothstep(rise-.046,rise+.054,min(head,1.7*(p.y-level)));
    damp=max(damp,1.-smoothstep(.011,.055,p.y-level));
    float wet=1.-smoothstep(.013,.088,min(head,p.y-level));
    float core=g.w*(1.-smoothstep(.095,.43,dot(g.xy,g.xy)));
    float mineral=mix(.29+.42*m.z,g.z,.18+.82*core);
    vec3 sand=mix(vec3(.47,.285,.15),vec3(.95,.824,.63),mineral);
    sand=mix(sand,vec3(.115,.071,.048),smoothstep(.96-.064*seam,.993,g.z)*(.11+.89*core));
    sand*=mix(vec3(1.),vec3(.32,.258,.216),damp)* (1.-.24*wet);
    sand*= (1.-.41*seam+.18*lens)*(.76+.31*core)*(.78+.31*m.z+.21*m.w);
    sand*=mix(vec3(1.),vec3(.49,.42,.38),iron*.88);
    sand*=1.+.25*lamina;
    vec3 t=side&&n.x<-.5?vec3(0,0,1):vec3(1,0,0);
    vec3 b=side?vec3(0,1,0):vec3(0,0,1);
    vec2 bump=g.xy*(.21+.78*core)+m.xy*.41;
    vec3 N=normalize(n+t*bump.x+b*bump.y);
    float sun=max(dot(N,light),0.);
    vec3 color=sand*(vec3(.19,.224,.28)+vec3(1.12,.96,.78)*sun);
    if(!side){
        float film=1.-smoothstep(-.003,.042,p.y-sea(p.xz));
        color+=film*smoothstep(-.002,.003,p.y-sea(p.xz))*(vec3(.055,.089,.124)+.9*pow(max(0.,dot(N,normalize(eye+light))),55.));
    }
    return color*(.5+.5*smoothstep(0.,.09,p.y));
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(-.17,.83,1.):vec3(-.268,.76,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 target=macro?vec3(-.43+1.25*sat(uOpen),.48+.34*sat(uOpen),.36):vec3(0,.477,0);
    vec3 ro=target+3.*eye+(right*uv.x+up*uv.y)*(macro?.98:2.53);
    vec3 rd=-eye;
    vec2 a=(-extent-ro.xz)/rd.xz,b=(extent-ro.xz)/rd.xz;
    float lo=max(a.x,b.y),hi=min(min(b.x,a.y),ro.y/eye.y);
    vec3 endP=ro+rd*hi;
    if(lo>=hi||endP.y>max(terrain(endP.xz),sea(endP.xz))){
        vec2 q=ro.xz+rd.xz*(ro.y/eye.y);
        vec2 d=max(abs(q)-extent,0.);
        float sh=length(max(abs(q+light.xz*.21)-extent,0.));
        return vec3(.048,.066,.083)*(.81-.18*q.y+.04*noise2(120.*q)+.09*noise2(3.*q))
           *(.25+.75*smoothstep(0.,.19,length(d)))*(.45+.55*smoothstep(0.,.32,sh));
    }
    vec3 entry=ro+lo*rd;
    bool side=entry.y<=max(terrain(entry.xz),sea(entry.xz));
    if(!side){
        for(int i=0;i<17;i++){
            float mid=(lo+hi)*.5;
            vec3 h=ro+mid*rd;
            if(h.y>max(terrain(h.xz),sea(h.xz)))lo=mid;else hi=mid;
        }
    }
    vec3 p=ro+lo*rd;
    vec3 wall=a.x>b.y?vec3(-1,0,0):vec3(0,0,1);
    float depth=p.y-terrain(p.xz);
    if(depth<.0001)return sediment(p,side?wall:slope(p.xz,false),eye,side);
    vec3 N=side?wall:slope(p.xz,true);
    // Integrate short ripples over the footprint of the transmitted ray.
    vec3 ray=refract(rd,side?wall:normalize(mix(vec3(0,1,0),N,.39)),.75);
    float path=depth/max(.25,-ray.y+.29*ray.x);
    for(int j=0;j<3;j++){
        vec3 test=p+ray*path;
        path=max(0.,path+(test.y-terrain(test.xz))/max(.25,-ray.y+.29*ray.x));
    }
    vec3 bed=p+ray*path;
    bed.y=terrain(bed.xz);
    vec3 base=sediment(bed,slope(bed.xz,false),eye,false);
    vec3 trans=exp(-path*vec3(7.,3.5,2.7));
    vec3 R=reflect(rd,N);
    vec3 sky=mix(vec3(.1,.24,.32),vec3(1.55,2.25,3.),smoothstep(.33,.83,R.y));
    float glint=max(dot(R,normalize(vec3(.455,.46,-1.))),0.);
    sky+=vec3(1.,.94,.8)*(3.7*pow(glint,52.)+29.*pow(glint,540.));
    if(side)sky+=vec3(.27,.56,.65)*exp(-38.*(sea(p.xz)-p.y));

    float F=.02+.98*pow(sat(1.-dot(N,eye)),5.);
    float focus=sea(p.xz)*4.-sea(p.xz+vec2(.011,0))-sea(p.xz-vec2(.011,0))
          -sea(p.xz+vec2(0,.011))-sea(p.xz-vec2(0,.011));
    base*=side?.85:.88+.55*smoothstep(.0004,.0034,focus);
    if(side)base*=.7+.3*smoothstep(0.,.045,depth);
    return mix(base*trans+vec3(.009,.093,.117)*(side?.64:1.)*(1.-trans),sky,F);
}
void main(){
    phase=6.2831853*fract(uTime/3.);
    level=.374+.34*sat(uOpen)+.077*cos(phase-2.4);
    light=normalize(uLightMode==2?vec3(-1,.25,.26):uLightMode==3?vec3(.3,.62,-1):vec3(-1.,.64,.315));
    vec2 q=gl_FragCoord.xy-.5*uResolution;
    float scale=uCamMode==1?uResolution.y:min(uResolution.y,uResolution.x*.75);
    vec3 c=.5*(render((q+vec2(.24,.19))/scale)+render((q-vec2(.24,.19))/scale));
    c=max(c,vec3(.004));
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}

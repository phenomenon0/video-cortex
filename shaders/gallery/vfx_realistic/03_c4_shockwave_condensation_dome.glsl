#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// C4 shockwave condensation dome | slow-motion desert exposure
// Original study and look reference: glsl-studies/credit.md
// David Hoskins hash, Jorge Jimenez IGN and Krzysztof Narkowicz filmic fit.
// See THIRD_PARTY_NOTICES.md. All fields are in arbitrary scene units.
uniform float uLoop;
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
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
const mat3 M3 = mat3(
     0.00,  0.80,  0.60,
    -0.80,  0.36, -0.48,
    -0.60, -0.48,  0.64
);
float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 5; i++) {
        v += a * noise2(p);
        p = m * p * 2.04 + vec2(17.3, 9.1);
        a *= 0.5;
    }
    return v;
}
vec3 acesFilmicSoft(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    vec3 mapped = (x * (a * x + b)) / (x * (c * x + d) + e);
    mapped = mapped / (1.0 + 0.038 * mapped);
    return clamp(mapped, 0.0, 0.985);
}
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
vec4 lattice(uvec4 h){
    h^=h>>16u; h*=0x7feb352du; h^=h>>15u; h*=0x846ca68bu; h^=h>>16u;
    return vec4(h)*(1./4294967296.);
}
float n3(vec3 x){
    ivec3 i=ivec3(floor(x));
    vec3 f=fract(x); f=f*f*(3.-2.*f);
    uvec4 k=uint(i.x+317*i.y+100003*i.z)+uvec4(0,317,100003,100320);
    vec4 h=mix(lattice(k),lattice(k+1u),f.x);
    return mix(mix(h.x,h.y,f.y),mix(h.z,h.w,f.y),f.z);
}
float eddies(vec3 p){
    float f=0.;
    float a=.51;
    for(int i=0;i<5;i++){
        f+=a*n3(p);
        p=M3*p*2.12+7.8;
        a*=.51;
    }
    return f-.5;
}
float age,R,heat,alive,cloud,lift;
vec3 key,sun;
vec3 horizon=vec3(.152,.201,.252);
float ridgeHeight(float x,float j){
    vec2 uv=vec2(x*3.3+53.*j,7.16+j);
    return (.164-.047*j)*(.77*fbm2(uv)+.19*fbm2(uv*5.)+.07*fbm2(uv*23.))-.018*j;
}
// Shallow dry washes, gravel fans, distance-filtered scree.
float bed(vec2 p){
    float fan=fbm2(p*vec2(1.1,2.7)+4.);
    return .19*(fan-.5)+.049*(fbm2(p*vec2(6.,14.))-.5);
}
float relief(vec2 p){
    float rock=fbm2(p*43.);
    return bed(p)+.018*(rock-.5)+.018*smoothstep(.62,.83,rock);
}
float groundHit(vec3 ro,vec3 rd){
    if(rd.y>-.014)return 1.e4;
    float t=(ro.y-.15)/(-rd.y);
    for(int i=0;i<64;i++){
        vec3 p=ro+t*rd;
        float d=p.y-bed(p.xz);
        if(d<.001 || t>22.)break;
        t+=d/(.52-rd.y);
    }
    return t;
}
vec3 landscape(vec3 ro,vec3 rd,float farT){
    float h=max(-.09,rd.y);
    float a=rd.x/max(.1,-rd.z);
    vec2 sk=vec2(a*2.,h*7.);
    float bank=fbm2(sk+fbm2(sk*2.1));
    float haze=exp(-max(0.,h)*9.);
    float west=exp(-sq((a+.5)*1.72));
    vec3 lightSky=mix(horizon,vec3(.63,.47,.33),west*.66);
    vec3 c=mix(vec3(.019,.045,.082),lightSky,haze)*(.44+bank);
    c+=vec3(.26,.16,.102)*west*exp(-sq((h-.14)*6.))*(.3+bank);
    for(int i=0;i<3;i++){
        float j=float(i);
        float ridge=ridgeHeight(a,j);
        float below=max(ridge-h,0.);
        vec2 face=vec2(a,h)*vec2(34.,21.)+j*18.;
        float fold=fbm2(face);
        float spurs=fbm2(face*2.8+fold*2.);
        float slope=(ridgeHeight(a+.006,j)-ridgeHeight(a-.006,j))*31.;
        float sunward=sat(.14+slope*.8+fold*1.5+spurs-.92);
        vec3 rock=vec3(.021,.033,.049)+vec3(.13,.091,.053)*sunward*exp(-below*37.);
        float fog=sat(.42-.172*j+.12*west+.34*smoothstep(0.,.13,below+.038*(spurs-.5)));
        c=mix(c,mix(rock,lightSky,fog),1.-smoothstep(ridge-.0009,ridge+.0009,h));
    }
    c=mix(c,mix(vec3(.09,.118,.147),vec3(.208,.16,.118),west),.61*(1.-smoothstep(-.036,.03,h)));
    if(farT<70.){
        vec2 p=ro.xz+farT*rd.xz;
        float r=length(p);
        float e=.006+.00027*farT*farT;
        float b=relief(p);
        float gravel=fbm2(p*74.);
        float wash=fbm2(p*vec2(2.1,5.2)+b*3.);
        float shadow=1.;
        for(int i=1;i<10;i++){
            float d=.017*float(i*i);
            shadow=min(shadow,smoothstep(-.024,.036,b+key.y*d-relief(p+key.xz*d)));
        }
        vec3 normal=normalize(vec3(b-relief(p+vec2(e,0)),e*1.34,b-relief(p+vec2(0,e))));
        vec3 toward=vec3(-p.x,.47*R,-p.y);
        float occ=smoothstep(.72,1.15,r/R+.19*b);
        vec3 shadowRay=vec3(p.x,b,p.y)-vec3(.39*age*age*R,lift*R,0.);
        float keyDepth=max(0.,-dot(shadowRay,key));
        float cone=length(shadowRay+key*keyDepth)/R;
        float screen=smoothstep(.05,.52,cone);
        shadow*=1.-alive*(1.-smoothstep(.48,.8,age))*(1.-screen);
        vec3 light=vec3(.076,.104,.134)+sun*.42*shadow*max(0.,dot(normal,key));
        light*=1.-alive*.52*(1.-occ)*(1.-smoothstep(.33,.84,age));
        light+=heat*vec3(1.,.32,.074)*(.18+.82*(1.-occ))*
                (.06+max(0.,dot(normal,normalize(toward))))/(.18+dot(toward,toward));
        vec3 soil=mix(vec3(.173,.126,.096),vec3(.46,.372,.273),smoothstep(.22,.8,wash+.33*(gravel-.5)))*(.54+.89*gravel)*light;

        c=mix(soil,c,smoothstep(4.,17.,farT));
    }
    return c;
}
// Normalized expanding coordinates. Droplets form in a short-lived layer,
// with longer residence in damp pockets. Dust stays low behind the front.
vec3 medium(vec3 p,out float temp){
    float r=length(p),s=length(p.xz);
    float vapor=0.,dust=0.,soot=0.;
    temp=0.;
    // Wind shears the trailing filaments more strongly than the fresh edge.
    if(r>.54 && r<1.18 && cloud>0.){
        float lag=max(age-.145,0.);
        vec3 v=p;
        v.x-=lag*(.32+.35*p.y);
        v.y*=1.045+.1*v.x+.04*v.z;
        float front=1.-length(v);
        float flow=eddies(v*3.7-vec3(age,0.,0.));
        front+=flow*(.042+lag*.31);
        v.y+=flow*.091;
        vec3 q=v*vec3(3.5,5.,4.);
        q.x-=age*1.2+max(front,0.)*2.;
        float cell=eddies(q+1.5);
        float fibers=eddies(q*vec3(1.7,6.,3.)+cell*3.2);
        float threads=eddies(q*vec3(4.,14.,9.)+fibers*2.4);
        float wet=.377+.65*cell+.40*fibers-.115*v.x-.17*v.z+.11*threads;
        float left=wet-age-.22*smoothstep(.32,.58,age);
        float gap=front+.028*cell+.009*fibers;
        float width=.019+.135*max(0.,left)+.062*fibers;
        float sheet=smoothstep(-.007,.01,gap)*exp(-max(0.,gap)/max(.009,width));
        float streamer=smoothstep(.015,.09,gap)*(1.-smoothstep(.09,.21,gap));
        sheet+=.49*streamer*smoothstep(.02,.25,fibers+.57*threads+.23*cell);
        vapor=cloud*2.58*sheet*smoothstep(-.04,.14,left)*max(0.,.85+cell+1.36*fibers+.83*threads)
             *smoothstep(.54,.65,r)*(1.-smoothstep(.18,.28,gap))*(1.-smoothstep(1.1,1.18,r));
    }
    if(p.y<.28 && s<1.24){
        // Wind carries loose soil downrange while heavier material settles.
        float late=max(age-.27,0.);
        vec3 g=p;
        g.x-=late*(.28+1.05*p.y);
        float rad=length(g.xz);
        vec2 dir=g.xz/max(.03,rad);
        float loose=fbm2(dir*3.4+g.xz*2.);
        vec3 q=g*vec3(7.,22.,10.);
        q.xz-=dir*(age*.9+g.y*2.);
        q.y-=age*1.7;
        float fan=eddies(q+3.8);
        float grain=eddies(q*2.7+fan*2.6);
        float height=.046+.117*loose+.19*fan+.116*grain;
        float lead=.63+.42*loose+.08*fan+.1*age;
        float wake=smoothstep(-.03,.18,lead-rad+.24*grain);
        float loss=late*(.23+.17*loose);
        float dens=height-p.y-.05*rad-loss;
        dust=20.*smoothstep(-.048,.041,dens)*wake*(.44+.86*loose)
              *smoothstep(-.07,.01,p.y)*(1.-smoothstep(1.09,1.24,s))*(1.-smoothstep(.21,.28,p.y));
    }
    // Entrained column bends as it lifts. A smaller branch trails the main plume.
    float late=max(0.,age-.25);
    vec3 x=p;
    x.x-=age*p.y*.61+late*.24;
    x.z+=.07*p.y;

    float core=length((x-vec3(-.12,lift,.03))*vec3(1.02,.79,1.))-.167;
    float tail=length((x-vec3(.155,lift*.65,-.075))*vec3(1.,1.07,1.))-.181;
    float base=length(vec2(length(x.xz),1.6*(x.y-.071)))-.205;
    float edge=min(core,min(tail,base));
    if(edge<.29){
        vec3 q=x*vec3(9.,8.,9.)-vec3(age*1.1,age*3.3,0.);
        q+=vec3(n3(q*.73),n3(q*.71+5.),n3(q*.69-3.))*.85;
        float folds=eddies(q*3.1);
        float w=eddies(q)+.47*folds;
        float clear=smoothstep(.44,1.,age);
        float inside=-edge+w*.49+.048-clear*(.39-.11*p.y);
        soot=34.*(1.-smoothstep(.19,.29,edge))*smoothstep(-.042,.043,inside);
        float tongue=eddies(q*vec3(1.67,.86,1.34)+w);
        float hot=.68-.73*p.y-.44*age+1.36*inside-.88*w+1.25*tongue+.65*folds;
        temp=sat(hot)*(.38+.62*(1.-smoothstep(.055,.173,edge)));
    }
    return vec3(vapor,dust,soot)*alive;
}
void main(){
    age=fract(uTime/3.-.11);
    alive=smoothstep(0.,.065,age)*(1.-smoothstep(.94,1.,age));
    R=(.055+1.88*(1.-exp(-age*5.3)))*(.96+.08*sat(uOpen));
    lift=.074+.50*age;
    cloud=smoothstep(.099,.218,age)*(1.-smoothstep(.57,.73,age));
    heat=alive*(1.-smoothstep(.19,.49,age))*(1.2+2.8*exp(-age*8.));
    if(uLightMode==1) heat*=.028;
    key=normalize(uLightMode==2?vec3(1.,.14,.08):uLightMode==3?vec3(-.25,.36,-1.):vec3(-.74,.33,-.78));
    sun=uLightMode==2?vec3(1.3,.8,.46):vec3(1.2,1.09,.93);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 ro=macro?vec3(-1.3,1.08,4.5):vec3(0.,.58,5.);
    vec3 fw=normalize((macro?vec3(.35,.85,0.):vec3(0.,.68,0.))-ro);
    vec3 rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 rd=normalize(fw*(macro?2.86:1.39)+uv.x*rt+uv.y*cross(rt,fw));
    float ground=groundHit(ro,rd);
    vec3 bg=landscape(ro,rd,ground);
    vec3 eye=ro/R;
    float b=-dot(eye,rd);
    float d2=dot(eye+b*rd,eye+b*rd);
    float halfSpan=sqrt(max(0.,sq(1.29)-d2));
    float start=b-halfSpan, last=min(b+halfSpan,ground/R);
    int steps=uResolution.x<500.0 && !macro ? 172 : 272;
    float dt=(last-start)/float(steps);
    float jitter=fract(52.9829189*fract(dot(gl_FragCoord.xy,vec2(.06711056,.00583715))));
    vec3 col=vec3(0.);
    float T=1.;
    if(dt>0. && alive>0.){
        for(int i=0;i<steps;i++){
            vec3 p=eye+rd*(start+dt*(float(i)+.47+.06*jitter));
            float temp;
            vec3 m=medium(p,temp);
            float sigma=m.x+m.y+m.z;
            if(sigma<.001)continue;
            float unused;
            vec3 od=.057*medium(p+.042*key,unused)+.14*medium(p+.143*key,unused)
                   +.29*medium(p+.36*key,unused);
            float direct=exp(-dot(od,vec3(1.15,1.3,1.)));
            vec3 lamp=p-vec3(0.,lift*.8,0.);
            float fwd=1./max(.18,1.+.78*dot(rd,lamp)/max(length(lamp),.001));
            vec3 irradiance=vec3(.048,.072,.11)*(.53+p.y)+sun*direct*.54;
            vec3 fire=heat*vec3(1.,.49,.2)/(.057+dot(lamp,lamp));
            vec3 mist=irradiance*(.8+.2*p.y)+fire*.033*fwd;
            vec3 sand=irradiance*vec3(.4,.315,.24)+fire*.032*(1.-smoothstep(.68,.95,length(p.xz)));
            vec3 smoke=irradiance*.315+heat*vec3(5.5*pow(temp,4.),3.15*pow(temp,5.),1.39*pow(temp,7.));
            float tr=exp(-sigma*dt);
            col+=T*(1.-tr)*(mist*m.x+sand*m.y+smoke*m.z)/sigma;
            T*=tr;
            if(T<.02)break;
        }
    }
    col+=T*bg;
    col+=heat*vec3(.046,.021,.007)*exp(-d2*3.7);
    col=pow(acesFilmicSoft(col*(max(.3,1.-.44*dot(uv,uv)))),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}

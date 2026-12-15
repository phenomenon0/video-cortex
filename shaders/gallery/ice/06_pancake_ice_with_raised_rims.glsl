#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-06-pancake-ice-with-raised-rims
// Pancake ice under a low polar sun. Rafted floes ride above a grease-ice matrix.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uLightMode,uCamMode;
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031,.11369,.13787));
    q += dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}
float fbm(vec2 p) {
    mat2 twist = mat2(1.68,1.20,-1.20,1.68);
    float sum = 0.0, amplitude = .53;
    for(int i=0;i<4;i++) {
        sum += amplitude*noise2(p);
        p = twist*p+vec2(3.2,7.1);
        amplitude *= .5;
    }
    return sum;
}
float sq(float x) { return x*x; }
mat2 rotate2(float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}

// Periodic random sequential packing, outer bounding radii in metres.
const int count=71;
const vec3 packIce[count]=vec3[](
 vec3(-0.38000,-0.62000,0.81000),
 vec3(1.15000,-1.12000,0.61000),
 vec3(-1.76000,0.21000,0.63000),
 vec3(0.90000,0.74000,0.73000),
 vec3(1.41096,-2.66160,0.62977),
 vec3(-2.41693,-0.66212,0.35156),
 vec3(-2.58392,-1.71382,0.64216),
 vec3(2.14244,-0.26939,0.62261),
 vec3(0.25189,2.14944,0.32919),
 vec3(-1.60420,1.64828,0.70673),
 vec3(2.98793,1.22946,0.51689),
 vec3(-0.85765,-2.56352,0.45353),
 vec3(-0.65984,1.13200,0.28841),
 vec3(-2.83040,2.11863,0.36925),
 vec3(0.20472,1.46041,0.18102),
 vec3(-1.57716,-2.07216,0.33012),
 vec3(-0.52502,1.95053,0.36379),
 vec3(2.08924,0.98146,0.39468),
 vec3(-0.12383,-2.55268,0.24142),
 vec3(2.51506,-2.21316,0.27200),
 vec3(0.58206,2.96233,0.24657),
 vec3(2.28359,1.81742,0.28706),
 vec3(-0.92803,2.62375,0.30008),
 vec3(2.26330,2.44246,0.22533),
 vec3(2.42326,-1.51318,0.32646),
 vec3(-1.61251,-0.73543,0.24321),
 vec3(-0.09458,0.90024,0.16776),
 vec3(2.73275,-2.67852,0.22078),
 vec3(-0.34116,-2.07628,0.20332),
 vec3(-0.73879,-1.80951,0.22445),
 vec3(-0.22773,-1.61642,0.15734),
 vec3(0.58744,-1.75895,0.20911),
 vec3(-1.99466,-2.82688,0.47403),
 vec3(-0.74943,0.51523,0.27248),
 vec3(1.23459,1.93094,0.43039),
 vec3(0.61658,-2.48115,0.13755),
 vec3(0.57781,2.53258,0.14628),
 vec3(-0.25955,2.85520,0.33086),
 vec3(2.76022,2.76619,0.28492),
 vec3(0.63409,-0.13857,0.14345),
 vec3(0.30875,-1.35891,0.17780),
 vec3(-0.15814,0.43234,0.16153),
 vec3(0.18926,-2.05228,0.17383),
 vec3(-2.88519,0.23884,0.31116),
 vec3(-2.63835,2.73458,0.16235),
 vec3(-1.89675,-1.12145,0.15459),
 vec3(1.74360,-1.84565,0.15860),
 vec3(1.85640,2.05068,0.13570),
 vec3(-2.53859,0.75306,0.13956),
 vec3(-2.92231,-0.61451,0.14082),
 vec3(-2.79408,-2.78795,0.18827),
 vec3(0.78033,-2.19364,0.13392),
 vec3(0.58646,1.70510,0.20590),
 vec3(1.92437,-1.29311,0.14122),
 vec3(2.64265,-1.05000,0.14899),
 vec3(-1.41376,-1.16578,0.13979),
 vec3(-2.29003,2.53036,0.21478),
 vec3(-2.87734,-0.30768,0.13888),
 vec3(-0.19422,1.39319,0.16751),
 vec3(1.03194,-0.30920,0.15650),
 vec3(2.50663,0.47582,0.18851),
 vec3(1.83173,2.46442,0.13518),
 vec3(2.26647,-2.68376,0.16839),
 vec3(-1.09041,-1.51449,0.13994),
 vec3(-1.08133,0.87748,0.14733),
 vec3(2.30570,2.88227,0.16561),
 vec3(0.30492,-2.65363,0.16581),
 vec3(1.76733,1.44175,0.14683),
 vec3(-1.74300,-1.52468,0.13851),
 vec3(-1.86000,2.52561,0.15559),
 vec3(-2.33298,0.96675,0.13764));
float t;
const vec2 K=vec2(.35,-.39);
vec2 surge(vec2 p){return -.112*normalize(K)*cos(dot(K,p)-t);}
float sea(vec2 p){return .112*sin(dot(K,p)-t)+.018*sin(dot(vec2(.86,.45),p)-2.*t);}
struct Pan{vec2 c;float r;float seed;};
vec3 relief(vec2 d,Pan f){
    vec2 p=d+f.seed*13.;
    float a=fbm(p*4./f.r*.48);
    float s=fbm(p*15.);
    float crush=smoothstep(.28,.74,fbm(p*2.8+9.)+.16*(f.seed-.5));
    float edge=f.r*(.953-.21*max(0.,a-.44)-.052*s-.07*crush*crush)-length(d);
    float width=(.022+f.r*.124)*(.51+.75*crush+.39*a);
    float rim=exp(-sq((edge/width-.76)*1.59));
    float crest=rim*(.07+1.19*s)*(.32+.83*crush);
    float h=(.006+.013*f.r)*(.76+.42*f.seed)+.007*(a-.5)+width*.49*crest+.004*s;
    return vec3(h*smoothstep(0.,width*.51,edge),rim*(.35+.65*crush),edge);
}
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
vec3 render(vec2 uv){
    vec3 fw=normalize(vec3(0,1,-.91));
    vec3 ray=fw+.414*(uv.x*vec3(1,0,0)+uv.y*cross(vec3(1,0,0),fw));
    vec3 ro=vec3(-.12,-2.73,2.28);
    if(uCamMode==1)ro=vec3(-.27,-2.02,1.035);
    vec2 slope=ray.xy/ray.z;
    vec2 base=ro.xy-ro.z*slope;
    vec2 p=base;
    for(int i=0;i<4;i++)p=base+slope*sea(p);
    vec2 q=p-surge(p);
    vec3 L=normalize(vec3(-.47,.88,.31));
    if(uLightMode==2)L=normalize(vec3(.99,.1,.19));
    if(uLightMode==3)L=normalize(vec3(-.05,1,.32));
    vec3 sun=vec3(1.97,1.27,.69);
    vec3 V=normalize(-ray);
    float hit=0.,nearby=1.,shade=1.;
    Pan best=Pan(vec2(0),1.,0.);
    vec2 loc=vec2(0);
    for(int i=0;i<count;i++){
        vec3 b=packIce[i];
        vec2 c=b.xy+6.*round((q-b.xy)/6.);
        vec2 d=p-c-surge(c);
        float r=b.z;
        if(dot(d,d)>sq(r+.55))continue;
        Pan f=Pan(c,r,hash(c));
        float gap=length(d)-.89*r;
        if(abs(gap)<.23) gap=-relief(d,f).z;
        nearby=min(nearby,gap);
        float reach=(.023+.08*r)/L.z;
        float along=clamp(dot(d,-L.xy)/dot(L.xy,L.xy),0.,reach);
        shade=min(shade,smoothstep(-.047,.046,length(d+along*L.xy)-r*.874));
        // Envelope of the tallest possible deposit and underlying plate.
        float cap=.036+.159*r;
        if(length(d)>r+cap*length(slope))continue;
        float hi=cap;
        for(int j=1;j<=28;j++){
            float z=cap*(1.-float(j)/28.);
            if(z<hit)break;
            vec2 u=d+slope*z;
            if(length(u)<r && relief(u,f).x>z){
                for(int k=0;k<5;k++){
                    float m=.5*(hi+z);
                    if(relief(d+slope*m,f).x>m)z=m;else hi=m;
                }
                hit=.5*(hi+z);best=f;loc=d+slope*hit;break;
            }
            hi=z;
        }
    }
    vec2 nw=K*(.112*cos(dot(K,p)-t))+vec2(.86,.45)*(.018*cos(dot(vec2(.86,.45),p)-2.*t));
    vec3 col;
    if(hit>0.){
        vec3 h=relief(loc,best);
        float e=.003;
        vec2 x=vec2(e,0);
        vec2 grad=vec2(relief(loc+x,best).x-relief(loc-x,best).x,relief(loc+x.yx,best).x-relief(loc-x.yx,best).x)/(.002+2.*e);
        vec2 a=loc+best.c;
        float salt=fbm(a*8.), grains=fbm(a*98.);
        vec3 N=normalize(vec3(-grad-nw+(vec2(grains,noise2(a*145.+3.))-.5)*(.054+.61*h.y),1));
        float sh=1.;
        for(int j=1;j<=9;j++){
            float l=.008*float(j*j);
            sh=min(sh,smoothstep(-.012,.012,hit+l*L.z-relief(loc+l*L.xy,best).x));
        }
        float wet=smoothstep(.001,.023,hit+.003*(grains-.5));
        float crust=.35*salt+.52*fbm(a*2.8)+.13*fbm(a*26.)+.085*(grains-.5);
        float frost=smoothstep(.25,.72,crust+.46*h.y+.27*(best.seed-.54));
        frost*=.33+.67*wet;
        vec3 albedo=mix(vec3(.102,.243,.284),vec3(.84,.93,.96),frost);
        albedo*=(.34+.66*wet)*(.91+.18*grains);
        col=albedo*(vec3(.147,.223,.299)+sun*max(dot(N,L),0.)*(.11+.89*sh));
        // Diffuse transmission through broken, porous rim crests.
        col+=vec3(.063,.107,.123)*h.y*(.35+.65*wet)*(.45+.55*sh);
        col+=vec3(.017,.035,.051)*(1.-frost)*wet;
        col+=sun*pow(max(0.,dot(N,normalize(V+L))),92.)*(.32-.21*frost)*sh;
    }else{
        vec2 w=rotate2(.27)*q*vec2(9.,28.);
        vec2 orbit=vec2(cos(t),sin(t));
        vec2 rip=vec2(fbm(w+orbit),fbm(w*1.48-orbit))-.5;
        vec3 R=reflect(-V,normalize(vec3(-nw+rip*vec2(.27,.59),1)));
        float contact=1.-smoothstep(-.045,.085,nearby);
        vec2 current=q+.067*vec2(fbm(q*7.),fbm(q*5.+8.));
        float clots=fbm(current*16.)*.46+fbm(current*4.5)*.54;
        float chips=smoothstep(.598,.757,clots+.21*(fbm(q*80.)-.5)+.083*contact);
        float slush=smoothstep(.44,.7,clots);
        col=mix(vec3(.005,.017,.023),vec3(.044,.093,.098),slush);
        col+=vec3(.068,.107,.155)*(.09+pow(max(1.-R.z,0.),3.)*3.);
        col+=sun*(2.5*pow(max(dot(R,L),0.),151.)+.24*pow(max(dot(R,L),0.),25.))*shade;
        col+=chips*vec3(.21,.29,.35)*(.48+.61*shade);
        // Scattered light just below the irregular waterline.
        col+=vec3(.027,.085,.096)*exp(-max(nearby,0.)*40.)*(.8+.8*rip.x);
        col*= (.48+.52*shade)*(.43+.57*(1.-contact));
    }
    col=mix(col,vec3(.5,.61,.73),smoothstep(1.,8.,p.y)*.29);
    return film(col);
}
void main(){
    t=6.2831853*fract(uTime/3.);
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/max(uResolution.y,1.);
    vec2 offset=vec2(.46,-.31)/max(uResolution.y,1.);
    vec3 col=.5*(render(uv-offset)+render(uv+offset));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}

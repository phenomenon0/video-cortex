#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-05-pinned-drop-slipping-down-a-surface
// Rain held on a waxy leaf; the rear contact releases as the advancing belly slides.
// uResolution: framebuffer dimensions in pixels. Optional uTime: seconds (default 0).
precision highp float;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
const float PI=3.14159265;
vec2 frame() {
    return (2.*gl_FragCoord.xy-uResolution)/min(uResolution.x,uResolution.y);
}

float hash(vec2 p) {
    vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float terrain(vec2 p) {
    mat2 m=mat2(1.62,1.19,-1.19,1.62);
    return .54*noise2(p)+.27*noise2(m*p+7.1)+.13*noise2(m*m*p+19.)+
           .06*noise2(m*m*m*p-8.3);
}
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen,uLoop;
float sq(float x){return x*x;}
float gauss(float x){return exp(-x*x);}
vec2 lightDir;
float px;

// Distance to edges of irregular areoles in the blade.
float net(vec2 p){
    vec2 f=fract(p),id=floor(p);
    float a=9.,b=9.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 t=vec2(i,j),k=t+id;
        vec2 d=t-f+.12+.76*vec2(hash(k),hash(k+23.));
        float r=dot(d,d);
        b=min(b,max(a,r));a=min(a,r);
    }
    return sqrt(b)-sqrt(a);
}
vec3 ribs(vec2 p){
    vec2 q=mat2(.883,-.469,.469,.883)*p;
    float axis=q.x-.39+.055*sin(q.y*2.);
    float x=abs(axis);
    float y=q.y-.73*x-.23*x*x+.049*(terrain(q*6.)-.5);
    float u=2.34*y+.22*sin(3.1*y)+.41*sign(axis);
    float side=0.,fold=0.;
    for(int i=0;i<2;i++){
        float row=floor(u)+float(i);
        float seed=hash(vec2(row,sign(axis)));
        float delta=u-row-.34*(seed-.5)-.13*sin(4.*x+6.*seed)*x;
        float branch=delta/(1.+x*.29);
        side+=gauss(branch/(.026+.024*seed))*exp(-.86*x);
        fold+=gauss(branch/.166);
    }
    float rib=gauss(axis/.036);
    side*=smoothstep(.005,.055,x);
    float h=.034*rib+.009*side+.032*fold*smoothstep(.008,.105,x)+.055*gauss(axis/.18);
    return vec3(h,rib,side);
}
vec3 blade(vec2 p){
    vec3 r=ribs(p);
    vec2 e=vec2(.003,0.);
    vec2 slope=vec2(ribs(p+e).x-ribs(p-e).x,ribs(p+e.yx).x-ribs(p-e.yx).x)/.006;
    vec2 q=p+.043*vec2(terrain(p*8.),terrain(p*7.+37.));
    float cells=net(q*8.);
    float mesh=gauss(cells/.059)*(.46+.75*noise2(11.*p))+.34*gauss(net(q*35.)/.13);
    float grain=terrain(p*93.);
    float tint=.6*terrain(p*3.)+.4*terrain(p*27.);
    vec3 green=mix(vec3(.003,.027,.021),vec3(.066,.159,.018),smoothstep(.23,.8,tint));
    green+=vec3(.027,.034,.003)*mesh;
    green=mix(green,vec3(.24,.29,.051),.69*r.y+.43*r.z);
    // Fine puckering of the cuticle between the vascular bundles.
    slope+=vec2(noise2(p*86.),noise2(p*86.+31.))*.17-.085;
    vec3 n=normalize(vec3(-slope,1.));
    float diffuse=max(0.,dot(n,normalize(vec3(lightDir,uLightMode==2?.18:.81))));
    float wax=pow(max(0.,dot(n,normalize(vec3(lightDir*.4,1.)))),34.);
    vec3 c=green*(.37+diffuse)*(.65+.7*grain)+vec3(.033,.055,.065)*wax*grain;
    if(uLightMode==3)c=green*1.65*(1.-.6*r.y-.36*r.z);
    return c*(.33+.98*gauss(length(p-vec2(-.42,.52))*.98));
}
// Each transverse section is a semiellipse. Integral of (1-y²)(1-k y)²
// from -1 to 1 is 4/3 (1+k²/5), so adjust radius as the rear pins.
vec4 state;
void setup(float t){
    float enter=max(0.,1.-t/.265);
    float run=max(0.,(t-.606)/.394);
    float load=smoothstep(.21,.66,t)*(1.-smoothstep(.665,.84,t));
    float b=.338+.224*load;
    float k=.11+.42*load;
    float a=sqrt(.334*.334*.338/(b*(1.+.2*k*k)));
    float y=.544+1.45*enter*enter-b-2.43*run*run;
    state=vec4(y,b,k,a);
}
vec3 cap(vec2 p){
    float v=(p.y-state.x)/state.y;
    float w=state.w*max(.2,1.-state.z*v);
    float x=p.x+.118+.082*(p.y-.544)+.017*sin((p.y-.544)*6.);
    float h=1.-v*v-sq(x/w);
    return vec3(h,w,v);
}
vec3 body(vec2 p){
    vec3 c=cap(p);
    float h=.9*c.y*sqrt(max(0.,c.x));
    return vec3((sqrt(max(0.,1.-c.x))-1.)*c.y,h,c.y);
}
// Choose the closest lattice site, leaving room for the full shadow in
// its cell. Exclude the smaller population from larger beads' footprints.
vec3 bead(vec2 p,float scale,float seed){
    vec2 u=p*scale+seed;
    vec2 cell=floor(u);
    vec2 mid=.5+.52*(vec2(hash(cell+4.),hash(cell+57.))-.5);
    float r=(.036+.115*pow(hash(cell+99.),3.))/scale;
    vec2 pos=(mid+cell-seed)/scale;
    float path=abs(pos.x+.118+.082*(pos.y-.544));
    if(path<.379+r+.06*hash(cell+78.))r=0.;
    return vec3(pos,r);
}
vec3 beads(vec2 p){
    vec3 a=bead(p,2.35,0.),b=bead(p,6.4,13.7);
    vec3 parent=bead(b.xy,2.35,0.);
    if(distance(parent.xy,b.xy)<parent.z+b.z+.012)b.z=0.;
    vec3 best=vec3(10.,0.,.01);
    for(int i=0;i<2;i++){
        vec3 c=i==0?a:b;
        if(c.z<=0.)continue;
        vec2 q=p-c.xy;
        float d=length(q)-c.z;
        if(d<best.x)best=vec3(d,.91*sqrt(max(0.,c.z*c.z-dot(q,q))),c.z);
    }
    return best;
}
vec3 water(vec2 p){
    vec3 a=body(p),b=beads(p);
    return a.x<b.x?a:b;
}
vec3 sky(vec3 r){
    vec2 uv=r.xy/(1.22+r.z);
    float leaves=terrain(uv*7.+3.)+.18*(terrain(uv*23.)-.5);
    float gap=smoothstep(.43,.51,leaves+.32*r.y);
    vec3 env=mix(vec3(.018,.042,.014),vec3(2.3,3.6,4.3),gap)*smoothstep(-.45,.28,r.z)+vec3(.23,.39,.41)*gauss((r.z+.67)/.105)*(.62+.4*r.y);
    float sun=max(0.,dot(r,normalize(vec3(lightDir,.71))));
    return env+vec3(1.,.94,.76)*(340.*pow(sun,780.)+5.*pow(sun,22.));
}
vec3 render(vec2 p){
    vec3 d=water(p);
    vec3 color=blade(p);
    vec3 shadowDrop=body(p+lightDir*state.w*.34);
    color*=.29+.71*smoothstep(-.16*state.w,.39*state.w,shadowDrop.x);
    for(int i=0;i<2;i++){
        vec3 c=i==0?bead(p,2.35,0.):bead(p,6.4,13.7);
        if(i==1){
            vec3 parent=bead(c.xy,2.35,0.);
            if(distance(parent.xy,c.xy)<parent.z+c.z+.012)continue;
        }
        if(c.z>0.)color*=.36+.64*smoothstep(.83,1.24,length((p-c.xy)/c.z+lightDir*.31));
    }
    if(d.x<px){
        vec2 e=vec2(max(.00025,min(.001,d.z*.04)),0.);
        vec2 g=vec2(water(p+e).y-water(p-e).y,water(p+e.yx).y-water(p-e.yx).y)/(2.*e.x);
        vec3 n=normalize(vec3(-g,1.));
        vec3 ray=refract(vec3(0.,0.,-1.),n,1./1.333);
        vec3 refl=reflect(vec3(0.,0.,-1.),n);
        vec2 hit=p+ray.xy*d.y/(-ray.z);
        float edge=clamp(1.+d.x/d.z,0.,1.);
        float down=max(0.,-dot(n.xy,lightDir));
        vec3 below=blade(hit);
        vec3 lens=below*(.84-.72*smoothstep(.52,1.,edge));
        lens+=(vec3(.065,.083,.016)+below*4.)*sq(down)*(gauss((edge-.74)/.19)+1.85*gauss((edge-.843+.026*n.x)/.035));
        float fres=.021+.979*pow(max(0.,1.-n.z),5.);
        lens=mix(lens,sky(refl),fres);
        color=mix(color,lens,1.-smoothstep(-px*.65,px*.65,d.x));
    }
    return color;
}
void main(){
    setup(fract(uTime/3.));
    lightDir=normalize(uLightMode==2?vec2(-1.,.12):uLightMode==3?vec2(.28,1.):vec2(-.68,.87));
    float scale=uCamMode==1?.51:1.;
    px=2.*scale/min(uResolution.x,uResolution.y);
    vec2 p=frame()*scale+(uCamMode==1?vec2(-.078,.119):vec2(0.));
    vec3 c=.5*(render(p+px*vec2(.23,.18))+render(p-px*vec2(.23,.18)));
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}

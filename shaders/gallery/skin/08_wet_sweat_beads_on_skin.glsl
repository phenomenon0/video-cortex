#version 300 es
// Wet sweat beads on skin: 3D curved anatomical skin specimen with refractive,
// surface-tension-flattened sweat droplets of varied sizes coalescing and slowly
// sliding along skin micro-furrows, lowering roughness, darkening wetted epidermis,
// and casting bright caustics onto the skin beneath.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

vec2 hash22(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
    float s = 0.54 * vnoise2(p);
    s += 0.28 * vnoise2(p * 2.09 + vec2(11.4, 5.2));
    s += 0.18 * vnoise2(p * 4.17 + vec2(3.7, 17.8));
    return s;
}
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
// Hash without Sine adapted from David Hoskins, ACES fit by Krzysztof Narkowicz.
// See THIRD_PARTY_NOTICES.md and credit.md (skin/08).
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
float bell(float a){return exp(-a*a);}
float px,phase,boost;
vec3 L;
vec2 slope(vec2 p){
    vec2 axis=vec2(.89,.456);
    return axis*(.038*dot(axis,p)-.23)+vec2(.04,.24+.016*p.y);
}
// Small cutaneous fields divided by broken creases and dimpled follicles.
vec3 relief(vec2 p){
    vec2 q=p+.12*vec2(vnoise2(p*2.),vnoise2(2.*p+7.));
    vec2 g=mat2(.85,.53,-.53,.85)*q*vec2(2.1,3.5);
    vec2 d=vec2(5.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=floor(g)+vec2(i,j);
        vec2 v=k+.09+.82*hash22(k)-g;
        float a=dot(v,v);
        d=vec2(min(d.x,a),min(d.y,max(d.x,a)));
    }
    float cut=exp(-5.*(d.y-d.x))*(.22+.88*vnoise2(p*5.));
    vec2 grainUV=mat2(.81,.586,-.586,.81)*q;
    float crease=bell((vnoise2(grainUV*vec2(3.,11.))-.48)*10.);
    cut+=.51*crease;
    vec2 id=floor(q*1.43);
    vec2 r=fract(q*1.43)-.2-.6*hash22(id+81.);
    float f=length(r*vec2(1.,.8))/(.055+.092*hash21(id+32.));
    float pore=bell(f*1.7)*(.46+.54*hash21(id+8.));
    float grain=fbm2(q*21.);
    float h=.047*fbm2(p*3.)+.014*grain-.008*cut-.023*pore+.006*bell((f-.89)*3.);
    return vec3(h,pore,cut);
}
float lane(float y,float i){
    return -.8+6.1*i-.19*y+.22*sin(1.06*y+i*5.)+.064*sin(y*3.+i);
}
struct Film {float z;vec2 grad;float wet;float shade;float focus;};
void bead(inout Film w,vec2 p,vec2 c,float radius,float run){
    vec2 a=p-c;
    if(dot(a,a)>5.*radius*radius)return;
    float eccentric=.105*sin(17.*c.x+3.*c.y)*(1.-run);
    vec2 e=vec2(1.-.08*run+eccentric,1.+.29*run-eccentric);
    vec2 q=a/(radius*e);
    q.x+=.16*q.y*run;
    float taper=1.+run*.15*q.y;
    float pin=.088*mix(sin(c.x*19.+c.y*4.),sin(.66*c.y),run);
    float shear=2.*pin*q.x;
    q.y+=pin*q.x*q.x;
    q.x*=taper;
    float rr=dot(q,q),r=sqrt(rr);
    float h=.85-.29*smoothstep(.13,1.,radius);
    float cap=sqrt(max(.038,1.09-rr));
    float z=radius*h*(cap-.3);
    if(rr>1.052)z-=radius*(rr-1.052);
    vec2 grad=-h*vec2(q.x*taper+q.y*shear,q.y+run*(.16*shear*q.y+q.x*(.16*taper+.15*q.x/taper)))/cap/e;
    float k=min(.06,.092*radius);
    float t=sat(.5+.5*(z-w.z)/k);
    w.z=mix(w.z,z,t)+k*t*(1.-t);
    w.grad=mix(w.grad,grad,t);
    vec2 axis=normalize(L.xy);
    float behind=-dot(q,axis);
    float crossD=dot(q,vec2(-axis.y,axis.x));
    w.shade=min(w.shade,1.-.52*bell(length(q+axis*.38)*.97)-.22*bell((r-.99)*8.));
    w.wet=max(w.wet,1.-smoothstep(.93,1.19,r));
    float caustic=bell((behind+.53*sq(crossD)-.64)*5.)*bell(1.64*crossD);
    caustic+=.42*bell((r-.815)*15.)*smoothstep(.18,.80,behind);
    w.focus=mix(w.focus,2.45*caustic*smoothstep(-.06,.08,z/radius),t);
}
Film water(vec2 p){
    Film w=Film(-.1,vec2(0),0.,1.,0.);
    for(int n=0;n<2;n++){
        float i=float(n);
        float t=fract(phase+.10+.47*i);
        float y=12.-24.*t+.46*sin(12.56637*t);
        float R=(1.04-.42*i)*boost*(.94+.12*t);
        float age=mod(p.y-y,24.);
        float filmNoise=vnoise2(p*vec2(4.,1.7));
        float dx=abs(p.x-lane(p.y,i));
        w.wet=max(w.wet,(1.-smoothstep(.17,.85,dx/((1.04-.42*i)*boost*(1.-.005*p.y))+.18*age/8.+.32*(filmNoise-.5)))*(1.-smoothstep(2.,12.,age))*smoothstep(0.,.65,age));
        bead(w,p,vec2(lane(y,i),y),R,1.);
    }
    for(int level=0;level<2;level++){
        float s=level==0?2.45:.77;
        for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
            vec2 id=floor(p/s)+vec2(i,j);
            vec2 seed=id+float(level)*61.+17.;
            if(hash21(seed+4.)>.63+.08*uOpen)continue;
            vec2 c=(id+.1+.8*hash22(seed))*s;
            float rad=s*(.045+.245*sq(hash21(seed+11.)))*boost;
            if(length(p-c)>2.24*rad)continue;
            for(int n=0;n<2;n++){
                float a=float(n);
                float dist=abs(c.x-lane(c.y,a));
                float age=mod(c.y-12.+24.*fract(phase+.10+.47*a)-.46*sin(12.56637*(phase+.10+.47*a)),24.);
                float regrow=smoothstep(.65,17.,age)*(1.-smoothstep(23.-.38*rad,23.98,age));
                rad*=mix(regrow,1.,smoothstep(.56,1.03,dist/boost+.38*a));
            }
            if(rad>.002)bead(w,p,c,rad,0.);
        }
    }
    return w;
}
// Fine tapered vellus shafts. Anchor at the same follicular pits as the relief.
vec2 down(vec2 p){
    vec2 g=p*1.43;
    vec2 result=vec2(0.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(g)+vec2(i,j);
        float seed=hash21(id+16.);
        if(seed<.887)continue;
        vec2 root=(id+.2+.6*hash22(id+81.))/1.43;
        root-=.12*vec2(vnoise2(root*2.),vnoise2(2.*root+7.));
        float angle=-.37+.98*(hash21(id+7.)-.5)+.28*sin(root.x);
        vec2 dir=vec2(cos(angle),sin(angle));
        vec2 v=p-root;
        float t=dot(v,dir)/(.24+3.9*(seed-.887));
        float d=dot(v,vec2(-dir.y,dir.x))+.135*t*t;
        float width=.010*(1.-sat(t));
        float cover=smoothstep(-.04,.05,t)*(1.-smoothstep(.68,1.,t));
        result=max(result,cover*vec2(bell(d/(width+.56*px))*min(1.,width/px*1.6),bell((d+.061*t)/(.016+.04*sat(t)))));
    }
    return result;
}
vec3 render(vec2 p){
    Film w=water(p);
    float mask=smoothstep(-px*.74,px*.74,w.z);
    vec3 N=normalize(vec3(slope(p),1.));
    vec3 D=normalize(vec3(N.xy-w.grad,1.));
    vec3 ray=refract(vec3(0,0,-1),D,.7502);
    vec2 b=p+ray.xy*max(w.z,0.)/max(.42,-dot(ray,N));
    vec3 f=relief(b);
    float stepP=max(.006,px*.49);
    vec2 delta=vec2(relief(b+vec2(stepP,0)).x,relief(b+vec2(0,stepP)).x)-f.x;
    vec3 n=normalize(N-vec3(delta/stepP,0.)*(1.-.45*w.wet));
    float mott=fbm2(b*.74);
    float blush=fbm2(b*.35+31.);
    vec3 skin=mix(vec3(.29,.088,.047),vec3(.52,.212,.128),mott);
    skin.gb*=.76+.42*blush;
    skin*=1.-.41*f.y-.115*f.z-.31*w.wet;
    vec3 H=normalize(L+vec3(0.,0.,1.));
    float dif=.115+.45*sat(dot(N,L)+.065)+.42*sat(dot(n,L));
    dif*=.78+.34*smoothstep(-7.,6.,b.y-.51*b.x);
    float spec=exp((dot(n,H)-1.)*(54.+80.*w.wet));
    vec3 col=skin*(vec3(1.,.93,.86)*dif*w.shade+w.focus*vec3(1.32,1.17,.95));
    col+=vec3(.81,.91,1.)*(.156+.59*w.wet)*spec*(1.-mask)*w.shade;
    vec3 R=reflect(vec3(0,0,-1),D);
    float fres=.0204+.9796*pow(1.-D.z,5.);
    vec3 U=normalize(cross(L,vec3(0.,1.,0.)));
    vec2 uv=vec2(dot(R,U),dot(R,cross(L,U)));
    float panel=1.-smoothstep(.84,1.12,length(uv*vec2(3.7,1.97)));
    panel*=.25+.75*bell((uv.y+.21)*3.);
    panel*=.55+.45*smoothstep(.0,.017,abs(uv.y-.165));
    panel*=.58+.42*smoothstep(-.23,.23,uv.x);
    vec3 sky=vec3(.028,.045,.078)+vec3(79.,80.,86.)*panel*smoothstep(.5,.8,dot(R,L));
    sky+=vec3(9,13,19)*exp((dot(R,normalize(vec3(.82,.18,.48)))-1.)*85.);
    sky+=vec3(3.4,4.8,6.1)*bell((R.z-.12)*6.)*smoothstep(-.4,.86,R.y);
    col*=1.-.41*mask*pow(1.-D.z,1.2);
    col=mix(col,sky,fres*mask);
    vec2 hair=down(b);
    col*=1.-.22*hair.y;
    col=mix(col,vec3(.065,.028,.018)+vec3(.21,.16,.095)*spec,.77*hair.x*(1.-mask));
    col*=max(.36,.94-.0037*dot(p,p)-.016*p.x);
    return max(col,vec3(.002));
}
void main(){
    phase=fract(uTime/3.);
    boost=1.+.16*sat(uOpen);
    float a=phase*6.2831853;
    L=normalize(vec3(-.74+.26*cos(a),.64+.18*sin(a),.63));
    if(uLightMode==2)L=normalize(vec3(-1.,.12,.16));
    if(uLightMode==3)L=normalize(vec3(.16,1.,-.08));
    px=(uCamMode==1?6.:15.)/max(1.,uResolution.y);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p.x-=.8;
    vec2 offset=px*vec2(.24,-.19);
    vec3 c=.5*(render(p+offset)+render(p-offset));
    c=pow(acesFilm(c),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(c,1.);
}

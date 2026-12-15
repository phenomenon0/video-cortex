#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}
float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}
float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}
vec2 intersectBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / (rd + vec3(1e-7));
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    float tNear = max(max(tsm.x, tsm.y), tsm.z);
    float tFar  = min(min(tbg.x, tbg.y), tbg.z);
    return vec2(tNear, tFar);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    vec3 mapped = clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
    // Leave headroom before gamma correction.
    return mapped * 0.945;
}
// Laminar to turbulent candle flame | thermal/04
// Original credit.md#shader-thermal-lib-04-laminar-to-turbulent-candle-flame
// Hoskins hash, Narkowicz filmic curve, Quilez distances, blends and normals.
// See THIRD_PARTY_NOTICES.md. Replaces original Jimenez IGN with midpoint sampling.
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float phase, draft, intensity, height;
vec2 axis(float h){
    float a=h*6.1-3.*phase;
    float b=h*10.-5.*phase;
    return vec2(.046*smoothstep(.0,.24,h),0.)+
        (h*h/(1.+2.3*sq(max(0.,h-.66))))*vec2(.095*sin(a)+draft*(.33+.111*sin(b)+.029*sin(1.7*h+2.*b)),
                 .036*cos(a)+draft*.07*cos(b));
}
// Pool level is the origin. Gravity stretches each overflow below a low lip.
float runnel(vec3 p,float x,float y,float top,float w){
    float z=sqrt(.36-x*x);
    vec3 q=p-vec3(x,y,z);
    q.x+=.011*sin(q.y*13.+x*21.);
    float r=w*(.64+.35*bell(q.y/w)+.42*smoothstep(y,top,p.y));
    q.y-=clamp(q.y,0.,top-y);
    return length(q)-r;
}
// Counter-twisted fibres disappear as the char opens up.
float braid(vec3 p){
    vec2 q=p.xz-vec2(.009,.004)*clamp((p.y+.04)/.183,0.,1.);
    float a=atan(q.y,q.x+1.e-7);
    return sin(4.*a+183.*p.y)*cos(2.*a-100.*p.y)*(1.-smoothstep(.117,.16,p.y));
}
float wick(vec3 p){
    vec3 a=vec3(0,-.04,0),b=vec3(.009,.143,.004),c=vec3(.045,.222,.002),d=vec3(.094,.253,-.01);
    float w=smin(sdCapsule(p,a,b,.021),sdCapsule(p,b,c,.018),.012);
    w=smin(w,sdCapsule(p,c,d,.016),.014);
    w=smin(w,length((p-d)*vec3(.86,1,1))-.022,.008);
    if(w<.025)w+=.004*(noise3(p*135.)-.5)+.00165*braid(p);
    return w;
}
vec2 scene(vec3 p){
    float r=length(p.xz);
    if(r>.81||p.y>.36)return vec2(max(r-.74,p.y-.31),0.);
    float a=atan(p.x,p.z+1e-7);
    float lip=.082-.036*cos(a)+.034*sin(3.*a+.24)+.023*sin(6.*a-1.)+.009*cos(11.*a);
    lip=.026+.5*(lip-.026+sqrt(sq(lip-.026)+.0004));
    float wall=r-.60-.009*sin(4.*a+p.y*2.)-.006*sin(9.*a-3.*p.y);
    float relief=noise3(p*vec3(15,8,15))-.5;
    wall+=.008*relief;
    float wax=smax(wall,p.y-lip+.012*relief,.068);
    float bowl=r-.427-.016*sin(5.*a)-.035*sin(a)-.74*p.y;
    wax=smax(wax,min(-bowl,p.y+.14),.068);
    if(p.z>.16){
        wax=smin(wax,runnel(p,-.355,-.39,.008,.053),.031);
        wax=smin(wax,runnel(p,-.253,-.144,.009,.04),.027);
        wax=smin(wax,runnel(p,.412,-.26,.072,.066),.044);
    }
    float pool=p.y-.015*exp(-max(-bowl,0.)*31.)-.019*exp(-max(r-.023,0.)*61.);
    pool=max(pool,r-.55);
    vec2 res=pool<wax?vec2(pool,1.):vec2(wax,0.);
    float w=wick(p);
    return w<res.x?vec2(w,2.):res;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0007;
    return normalize(k.xyy*scene(p+k.xyy*e).x+k.yyx*scene(p+k.yyx*e).x+
        k.yxy*scene(p+k.yxy*e).x+k.xxx*scene(p+k.xxx*e).x);
}
vec3 flame(vec3 ro,vec3 rd,float end,vec3 bg){
    vec2 hit=intersectBox(ro,rd,vec3(-.36,.02,-.32),vec3(1.21,1.72,.36));
    float start=max(hit.x,0.),dt=(min(end,hit.y)-start)/80.;
    if(dt<=0.)return bg;
    vec3 light=vec3(0);
    float tr=1.;
    for(int i=0;i<80;i++){
        vec3 p=ro+rd*(start+(float(i)+.5)*dt);
        float h=(p.y-.045)/height;
        if(h<0.||h>1.18)continue;
        vec2 q=p.xz-axis(h);
        float eddy=1.18*draft*smoothstep(.24,.88,h);
        float s=h*13.-phase*6.;
        q+=eddy*.031*sin(vec2(s,1.4*h+s*2.)+q.yx*15.);
        float r=length(q);
        float pulse=sin(s+1.6*sin(h*4.-phase*2.));
        float radius=.194*sqrt(1.-exp(-14.*h))*max(0.,1.-h)*(1.+eddy*.39*pulse);
        radius+=.033*eddy*bell((h-.94)/.105)*pulse;
        float edge=r-radius;
        float blue=bell((edge-.005)/.0095)*smoothstep(0.,.047,h)*(1.-smoothstep(.12,.32,h));
        float vapor=.158*(1.-smoothstep(.105,.43,h-.30*q.x));
        float hot=smoothstep(.118,.325,h+.28*q.x-.42*q.y+.025*sin(s)*draft+.048*sq(r/.15))*smoothstep(-.024,.024,r-vapor);
        float soot=hot*(1.-smoothstep(-.022,.003,edge))*smoothstep(.0,.038,radius)*(1.-smoothstep(.975,1.12,h));
        float heat=bell((h-.42)/.35)*(1.-.33*smoothstep(-.06,0.,edge));
        vec3 fire=mix(vec3(1.,.225,.012),vec3(1.,.63,.192),heat);
        vec3 e=fire*soot*(11.+10.*heat)*intensity+blue*vec3(.095,.71,4.75);
        if(uLightMode==1)e=vec3(.75*soot+.92*blue);
        light+=tr*e*dt;
        tr*=exp(-dt*(1.65*soot+.18*blue));
        if(tr<.02)break;
    }
    return light+tr*bg;
}
vec3 shade(vec3 p,vec3 n,vec3 v,float id){
    vec2 c=axis(.34);
    vec3 delta=vec3(c.x,.045+.34*height,c.y)-p;
    vec3 l=normalize(delta),r=reflect(-v,n);
    float f=noise3(p*92.);
    float fleck=noise3(p*263.);
    float grain=.55*noise3(p*22.)+.3*f+.15*fleck;
    vec3 key=normalize(uLightMode==3?vec3(.2,.5,-1):uLightMode==2?vec3(-1,.07,.13):vec3(-.7,.65,.35));
    float power=uLightMode==0?.052:uLightMode==1?.54:.39;
    float nl=max(0.,dot(key,n));
    vec3 fill=vec3(.76,.82,1.)*power*(.09+nl+.65*pow(max(0.,dot(key,r)),32.));
    float gain=uLightMode==1?0.:intensity;
    vec3 amber=vec3(1.,.48,.169)*gain;
    if(id>1.5){
        float charred=smoothstep(.022,.103,p.y+.042*(grain-.5));
        float ember=smoothstep(.16,.28,p.y+.064*(f-.5));
        return fill*.18+mix(vec3(.43,.216,.068),vec3(.004),charred)*(.32+grain-.24*braid(p))*(.33+gain)
            +vec3(1.,.084,.006)*ember*(.066+3.8*fleck*f*f)*gain;
    }
    if(id>.5){
        float rho=length(p.xz);
        float shore=length(p.xz)-.427-.016*sin(5.*atan(p.x,p.z+1e-7))-.035*p.x/max(rho,.001);
        float fr=.034+.966*pow(clamp(1.-dot(n,v),0.,1.),5.);
        vec3 reflectedWall=vec3(.84,.315,.061)*smoothstep(-.22,.105,-r.y);
        float ray=max(.0,-dot(r.xz,p.xz)/max(.001,dot(r.xz,r.xz)));
        float shadow=1.-smoothstep(.012,.026,length(p.xz+ray*r.xz-vec2(.01,.002)));
        vec3 refl=flame(p,r,2.,gain*reflectedWall+vec3(.012));
        refl*=1.-.92*shadow;
        refl+=gain*vec3(1.,.49,.18)*.32*bell((r.y-.23)*9.)*bell((r.x+.14)*4.)*(1.-shadow);
        refl+=gain*vec3(2.,1.14,.65)*bell((r.y-.48)*32.)*smoothstep(.25,.84,-r.z);
        float contact=smoothstep(.02,.097,length(p.xz));
        vec3 transmitted=amber*(vec3(.058,.046,.036)+vec3(.51,.36,.17)*exp(shore*13.)
             +vec3(.33,.21,.105)*exp(-rho*6.));
        return mix((fill+transmitted)*(.13+.87*contact),refl,fr);
    }
    vec3 frost=vec3(noise3(p*111.),noise3(p*98.+32.),noise3(p*123.))-.5;
    float bloom=smoothstep(.0,.36,-p.y+.07*grain);
    n=normalize(n+frost*(.023+.07*bloom));
    r=reflect(-v,n);
    float depth=max(0.,.036-p.y);
    float thick=0.;
    for(int i=1;i<=8;i++)thick+=clamp(-scene(p+l*.055*float(i)).x*24.,0.,1.)*.055;
    float ndl=dot(n,l);
    vec3 through=exp(-vec3(3.2,6.4,11.)*(.77*depth+thick));
    vec3 wax=vec3(1.,.77,.50)*(.86+.28*grain+.075*bloom*(fleck-.5));
    vec3 glow=amber*(through*(.31+.14*ndl)+.21*max(ndl,0.))/(.27+dot(delta,delta));
    float spec=pow(max(0.,dot(r,l)),58.);
    vec3 sheen=vec3(1.,.82,.58)*(.24*pow(max(0.,dot(r,normalize(vec3(-.77,.28,-.6)))),45.)+
        .16*pow(max(0.,dot(r,normalize(vec3(.75,.41,-.5)))),65.));
    float occ=clamp(scene(p+n*.057).x/.057,.2,1.);
    return wax*(fill+glow)*(.58+.42*occ)+sheen+amber*spec*.53+vec3(.007,.005,.004);
}
void main(){
    phase=6.28318530718*fract(uTime/3.);
    draft=mix(.54*pow(.5+.5*cos(phase-3.6),3.),1.,clamp(uOpen,0.,1.));
    intensity=1.+.045*sin(phase*4.)+draft*.13*sin(phase*6.);
    height=1.11+.053*sin(phase*3.)+.026*cos(phase*5.)+draft*(.095+.085*sin(phase*5.));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 ro=macro?vec3(.12,.74,2.25):vec3(.11,1.23,5.);
    vec3 fw=normalize((macro?vec3(.018,.163,0):vec3(.046,.397,0))-ro);
    vec3 rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 rd=normalize(fw*(macro?2.74:2.32-.16*clamp(uOpen,0.,1.))+uv.x*rt+uv.y*cross(rt,fw));
    vec3 col=vec3(.006,.008,.015)*(1.3-.84*dot(uv,uv));
    float t=length(ro)-1.5;
    for(int i=0;i<290;i++){
        vec3 p=ro+rd*t;
        vec2 d=scene(p);
        if(d.x<.00038){col=shade(p,normalAt(p),-rd,d.y);break;}
        t+=d.x*.55;
        if(t>length(ro)+1.3){t=12.;break;}
    }
    col=flame(ro,rd,t,col);
    if(uLightMode!=1){
        for(int i=0;i<9;i++){
            float h=.19+.081*float(i);
            vec2 x=axis(h);
            vec3 q=vec3(x.x,.045+h*height,x.y)-ro;
            float d=length(cross(q,rd));
            col+=vec3(1.,.314,.063)*intensity*(1.-h)*(.025*exp(-5.*d)+.062*exp(-13.*d));
        }
    }else col=vec3(dot(col,vec3(.299,.587,.114)));
    fragColor=vec4(pow(acesToneMap(max(col,vec3(.002))),vec3(1./2.2)),1);
}

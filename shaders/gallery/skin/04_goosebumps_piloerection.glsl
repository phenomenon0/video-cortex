#version 300 es
// Goosebumps (cutis anserina / piloerection) on a curved forearm skin specimen.
// WebGL2 / GLSL ES 3.00 standalone procedural study.
// uOpen (0..1) drives piloerection from flat resting skin to pronounced follicular domes with erect vellus hairs.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
// uOpen sets the minimum recruitment during the three-second reflex.
// Hash after David Hoskins, ACES fit after Krzysztof Narkowicz.
// See THIRD_PARTY_NOTICES.md and credit.md (skin/04).
out vec4 fragColor;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
vec4 hash42(vec2 p) {
    vec4 p4 = fract(vec4(p.xyxy) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
    p4 += dot(p4, p4.wzxy + 33.33);
    return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}
float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.52;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(9.7, 5.3);
        a *= 0.48;
    }
    return v;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

float phase,px;
vec3 V,L;
float arch(vec2 p){
    return -1.34*(1.-exp(-.011*sq(dot(p,vec2(.42,.91))+.9)))+.036*(noise2(p*1.3+6.)-.5);
}
vec4 seed(vec2 i){return hash42(i+vec2(35,78));}
vec2 site(vec2 i,vec4 r){return i+.5+.72*(r.xy-.5);}
float lift(vec2 p,vec4 r){
    float delay=.42*sin(.79*p.x+.46*p.y)+.37*(r.z-.5);
    float pulse=smoothstep(-.78,.74,-cos(phase-delay));
    return mix(pulse,1.,sat(uOpen));
}
// Height, tension, ostium, compressed shoulder
vec4 surface(vec2 p){
    vec4 h=vec4(arch(p),0,0,0);
    for(int a=-1;a<=1;a++)for(int b=-1;b<=1;b++){
        vec2 i=floor(p)+vec2(a,b);
        vec4 r=seed(i);
        vec2 c=site(i,r),d=p-c;
        if(dot(d,d)>.36)continue;
        float f=lift(c,r);
        float scale=.73+.46*r.w;
        vec2 u=d+vec2(.03,-.012)*f;
        u.y+=u.x*(r.z-.5)*.64;
        float t=length(u*vec2(.93,1.14))/(scale*(.145+.104*f));
        float g=exp(-t*t);
        float pit=exp(-dot(d,d)/.00086);
        float shoulder=f*exp(-sq((t-1.45)/.51));
        float amp=scale*(.016+(.085+.043*r.z)*f);
        h+=vec4(amp*g-.012*pit-.012*shoulder,g*f,pit,shoulder)*(1.-smoothstep(.49,.6,length(d)));
    }
    return h;
}
// Project onto a plane normal to the viewing or lighting ray.
vec3 plane(vec3 v,vec3 x){return x-v*dot(v,x);}
vec3 hair(vec3 p,vec3 skin){
    float best=0.,shadow=0.;
    vec3 ink=vec3(0);
    for(int a=-2;a<=2;a++)for(int b=-2;b<=2;b++){
        vec2 i=floor(p.xy)+vec2(a,b);
        vec4 r=seed(i),w=hash42(i+15.4);
        vec2 c=site(i,r);
        float len=.31+.67*w.x;
        vec2 delta=c-p.xy;
        if(dot(delta,delta)>sq(2.3*len+.42))continue;
        float f=lift(c,r);
        float az=-.33+.91*(w.y-.5)+.42*sin(c.y);
        float angle=.38+.15*w.z+f*(.53+.37*r.w);
        vec2 dir=vec2(cos(az),sin(az));
        vec3 axis=vec3(dir*cos(angle),sin(angle));
        vec3 bend=vec3(dir*sin(angle),-cos(angle))*(.14+.28*r.z)+vec3(-dir.y,dir.x,0)*(.68*w.w-.34);
        vec3 A=vec3(delta,arch(c)+(.73+.46*r.w)*(.016+(.085+.043*r.z)*f)-.021-p.z);
        vec3 mid=A+len*(.5*axis+.125*bend);
        if(length(plane(V,mid))>.58*len+.14 && length(plane(L,mid))>.58*len+.23)continue;
        A.z=surface(c).x-p.z-.008;
        vec3 prev=A;
        for(int j=1;j<=10;j++){
            float t=float(j)/10.;
            vec3 next=A+len*(axis*t+.5*bend*t*t);
            vec3 B=next-prev;
            vec3 dv=plane(V,B),dl=plane(L,B);
            float u=sat(-dot(prev,dv)/max(dot(dv,dv),1e-9));
            float s=sat(-dot(prev,dl)/max(dot(dl,dl),1e-9));
            vec3 q=prev+u*B,z=prev+s*B;
            float k=t+(u-1.)/10.;
            float rad=(.0042+.0045*w.z)*(1.-.87*k*k);
            float width=px*(.72+.79*smoothstep(1.3,4.8,abs(c.y)))+.00048;
            float cover=sat((rad+width-length(plane(V,q)))/(2.*width))*min(1.,rad/width*1.65);
            cover*=smoothstep(-.006,.004,dot(q,V));
            float pen=.009+.096*max(0.,dot(z,L));
            shadow=max(shadow,exp(-sq(length(plane(L,z))/pen))*rad/pen*(1.-smoothstep(.81,1.24,dot(z,L)))*smoothstep(0.,.03,dot(z,L)));
            if(cover>best){
                best=cover;
                vec3 tangent=normalize(axis+bend*k);
                float glint=exp(-sq((dot(tangent,normalize(V+L))-.28)/.26));
                float edge=dot(q,cross(V,tangent)/max(length(cross(V,tangent)),.001))/rad;
                float sheen=exp(-sq((edge+.44)/.32));
                float transmit=smoothstep(.44,1.,w.w);
                ink=vec3(.051,.022,.013)*(.58+1.75*w.w)+vec3(.35,.254,.17)*
                    (glint*.25+.14*k*k+.14*sheen+.085*sat(edge*edge)+.18*transmit)*(uLightMode==3?2.4:1.);
                ink=mix(ink,skin,.045+.24*transmit+.17*k);
            }
            prev=next;
        }
    }
    return mix(skin*(1.-.68*shadow),ink,best);
}
// Sulci separating islands of epidermis
float grain(vec2 p){
    vec2 uv=mat2(.86,.51,-.51,.86)*p*vec2(7.,12.);
    uv+=.53*vec2(noise2(7.*p),noise2(8.*p+26.));
    float a=5.,b=5.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 id=floor(uv)+vec2(i,j);
        vec2 d=id+.12+.76*seed(id).xy-uv;
        float t=dot(d,d);
        b=min(b,max(t,a));a=min(a,t);
    }
    float line=exp(-sq((sqrt(b)-sqrt(a))/.12));
    float crease=noise2(mat2(.92,-.39,.39,.92)*p*vec2(2.9,19.)+noise2(5.*p));
    return -.0022*line*(.34+noise2(p*11.))+.0041*noise2(p*23.)+.00175*noise2(p*67.)
           +.00075*noise2(p*134.)-.004*smoothstep(.56,.96,crease);
}
vec3 sampleSkin(vec2 pos){
    phase=6.2831853*fract(uTime/3.);
    px=(uCamMode==1?2.85:6.9)/max(1.,uResolution.x);
    vec2 sc=(pos-.5*uResolution)*px;
    V=normalize(vec3(0,-.81,.64));
    L=normalize(vec3(-.51,.84,.41));
    if(uLightMode==1)L=normalize(vec3(-.7,.12,.86));
    if(uLightMode==2)L=normalize(vec3(-1.,.15,.21));
    if(uLightMode==3)L=normalize(vec3(-.23,1.,.38));
    vec2 o=vec2(sc.x,sc.y/V.z)+vec2(.39,.46);
    // Approach from above to retain the front lip in shallow overhangs in projection.
    float hi=.4,lo=-1.5;
    for(int j=0;j<28;j++){
        float gap=hi-surface(o+V.xy*hi/V.z).x;
        if(gap<.00015)break;
        hi-=.4*gap;
    }
    for(int j=0;j<17;j++){
        float z=(hi+lo)*.5;
        if(z>surface(o+V.xy*z/V.z).x)hi=z;else lo=z;
    }
    vec3 p=vec3(o+V.xy*hi/V.z,hi);
    vec2 x=p.xy;
    vec4 m=surface(x);
    float e=.002;
    vec2 h=vec2(e,0);
    vec2 slope=vec2(surface(x+h).x-surface(x-h).x,surface(x+h.yx).x-surface(x-h.yx).x)/(.004);
    vec3 n=normalize(vec3(-slope,1));
    h.x=max(px*.62,.002);
    vec2 micro=vec2(grain(x+h)-grain(x-h),grain(x+h.yx)-grain(x-h.yx))/(2.*h.x);
    vec3 N=normalize(vec3(-slope-micro*(1.-.48*m.y),1));
    float sh=1.;
    for(int j=1;j<=8;j++){
        float t=.019*float(j*j);
        sh=min(sh,smoothstep(-.18,.24,(p.z+t*L.z-surface(x+t*L.xy).x)/t));
    }
    float red=fbm2(x*1.6+4.);
    float pigment=fbm2(x*6.1);
    float sun=fbm2(x*.65+12.);
    vec3 base=mix(vec3(.44,.137,.076),vec3(.56,.282,.164),red);
    float speck=smoothstep(.68,.89,pigment+.12*(noise2(x*28.)-.5));
    base*=vec3(1.,.96,.91)+vec3(.02,.28,.31)*(sun-.25)-vec3(.22,.25,.23)*speck;
    base*=.77+.44*pigment+.094*(noise2(x*74.)-.5);
    base+=vec3(.052,.058,.043)*m.y-vec3(.01,.018,.013)*m.w;
    float nd=dot(mix(n,N,.48),L);
    vec3 wrap=clamp((nd+vec3(.5,.31,.24))/vec3(1.5,1.31,1.24),0.,1.);
    vec3 color=base*(vec3(.19,.21,.27)+1.06*wrap*(.35+.65*sh))*(1.-.46*m.z);
    float gloss=pow(max(dot(N,normalize(V+L)),0.),58.);
    color+=vec3(.93,.94,1.)*(.188*gloss+.039*pow(max(dot(N,normalize(V+L)),0.),12.))*sh;
    float bank=exp(-sq((x.y-.37*x.x-1.6)/3.9));
    color*=vec3(.48,.4,.43)+vec3(.78,.87,.94)*bank;
    color=hair(p,color);
    color*=1.-.32*smoothstep(.12,.86,length(sc)/(px*uResolution.x));
    if(uLightMode==1)color=vec3(dot(color,vec3(.299,.587,.114)));
    return max(color,vec3(.001));
}
void main(){
    vec2 d=vec2(.241,-.19);
    vec3 c=sampleSkin(gl_FragCoord.xy+d);
    c+=sampleSkin(gl_FragCoord.xy-d);
    fragColor=vec4(pow(acesToneMap(.5*c),vec3(.454545)),1.);
}

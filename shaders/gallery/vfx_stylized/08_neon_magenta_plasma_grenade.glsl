#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float loopPhase() {
    return fract(uTime / 3.0);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

vec3 raySegDist(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float aDot = dot(u, u); // 1.0
    float bDot = dot(u, v);
    float cDot = dot(v, v);
    float dDot = dot(u, w);
    float eDot = dot(v, w);
    float D = aDot * cDot - bDot * bDot;

    float sc, tc;
    if (D < 1e-6) {
        sc = 0.0;
        tc = (bDot > cDot ? dDot / max(bDot, 1e-6) : eDot / max(cDot, 1e-6));
    } else {
        sc = (bDot * eDot - cDot * dDot) / D;
        tc = (aDot * eDot - bDot * dDot) / D;
    }

    tc = clamp(tc, 0.0, 1.0);
    // Recompute optimal ray parameter sc for clamped tc
    sc = max(dot(a + v * tc - ro, u), 0.0);

    vec3 pRay = ro + u * sc;
    vec3 pSeg = a + v * tc;
    return vec3(length(pRay - pSeg), tc, sc);
}
// Neon magenta plasma grenade | vfx_stylized/08
// Original study credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-stylized-lib-08-neon-magenta-plasma-grenade
// David Hoskins hash and Krzysztof Narkowicz filmic curve, see THIRD_PARTY_NOTICES.md.
float phase,clockA,spread,pulse,px;
vec3 eye,ray,key;
const vec3 rose=vec3(1.,.003,.235), uviolet=vec3(.27,.032,1.);
float sq(float x){return x*x;}
float line(float d,float w,float aa){return 1.-smoothstep(w-aa,w+aa,abs(d));}
vec2 polar(float a){return vec2(cos(a),sin(a));}
vec3 hot(float d,float w,float aa){
    float x=abs(d);
    return rose*(1.8*line(x,w,aa)+.59*exp(-x/(w*2.+.003)))
        +vec3(2.2,1.75,2.6)*line(x,w*.51,aa)*min(1.,w/aa);
}
vec3 arena(vec2 p,float shadow){
    float r=length(p),a=atan(p.y,p.x+1e-7);
    vec2 q=rot2(.38)*p/1.23+.5, f=fract(q)-.5;
    vec2 g=.5-abs(f);
    float edge=min(g.x,g.y),aa=min(.014,px*(1.+r*.32));
    float grit=fbm2(p*5.)+.32*vnoise2(p*105.);
    float base=.47+.3*hash21(floor(q))+.50*grit;
    float face=smoothstep(.006-aa,.009+aa,edge);
    float lip=line(edge-.014,.003,aa);
    vec3 c=vec3(.014,.021,.047)*base*(.22+.78*face+lip*1.4);
    float slot=abs(fract(a*24./TAU)-.5);
    float rim=line(r-3.96,.143,aa);
    c*=1.-.82*rim;
    c+=vec3(.037,.051,.088)*(line(r-3.79,.009,aa)+line(r-4.14,.011,aa));
    c+=rose*.25*line(r-3.96,.026,aa)*(1.-smoothstep(.38,.41,slot));
    c+=vec3(.08,.07,.19)*line(r-3.68,.045,aa)*line(slot-.445,.019,.012);
    vec2 dir=eye.xz/max(.001,length(eye.xz));
    float glint=exp(-sq(dot(p,vec2(dir.y,-dir.x))/(.15+.16*r)))*max(0.,dot(p,dir));
    c+=rose*(.19*glint+.29)*pulse*exp(-r*.97)*(.19+.81*face+lip)*sq(grit+.31);
    c*=exp(-shadow*2.8);
    float s=r/spread;
    vec2 u=p/max(.001,r);
    float curl=fbm2(4.*u+polar(clockA))-.48;
    float h=s+.065*curl+.012*sin(13.*a-clockA);
    vec3 energy=vec3(0);
    for(int i=0;i<3;i++){
        float age=fract(phase*2.+float(i)/3.+.29);
        float wave=.12+2.37*age*(1.32-.32*age);
        float envelope=smoothstep(0.,.13,age)*(1.-smoothstep(.61,1.,age));
        float w=(.012+.045*(1.-age))*(1.+.86*curl);
        energy+=envelope*(hot(h-wave,w,aa)+rose*.57*exp(-abs(h-wave)*7.));
        energy+=envelope*smoothstep(.42,.61,fbm2(u*7.+float(i)+polar(clockA)))*hot(h-wave+.105,.011,aa);
    }
    for(int i=0;i<21;i++){
        float id=float(i),b=(id+.6*hash11(id+4.))*TAU/21.;
        vec2 local=rot2(-b+.19)*p/spread;
        float t=local.x/(.62+1.47*hash11(id+8.)+.17*pulse);
        if(t>0. && t<1.){
            float crack=vnoise2(vec2(t*12.,id*33.+.8*sin(clockA*3.+id)))-.5;
            float width=(.018+.161*hash11(id+32.))*sq(1.-t)+.088*max(0.,1.-abs(t-.59)*3.)*step(.64,hash11(id+91.));
            energy+=hot(local.y+.16*crack*t,width+.003,aa)*(1.-smoothstep(.75,1.,t));
        }
    }
    // Tapered fragments swept ahead of the advancing wave.
    for(int i=0;i<16;i++){
        float id=float(i),age=fract(phase*2.+hash11(id*3.2));
        vec2 v=rot2(id*2.4+.56)*p/spread;
        float x=(v.x-1.24-age*1.16)/(.14+.34*hash11(id+19.));
        float fade=smoothstep(0.,.32,age)*(1.-smoothstep(.66,1.,age));
        if(abs(x)<1.)energy+=fade*hot(v.y+.03*x,.029*(1.-abs(x)),aa)*(1.-sq(x));
    }
    energy+=rose*.69*exp(-s*2.1);
    return mix(c+energy*(.62+.45*pulse),vec3(.009,.012,.032),smoothstep(4.2,9.,r));
}
// Analytic billow silhouettes. Each rolling eddy carries satellites on its rim.
float hit,shadow,front;
vec3 normal;
void bubble(vec3 o,float radius,vec2 floorP){
    vec3 v=eye-o;
    float b=dot(v,ray), disc=b*b-dot(v,v)+radius*radius;
    if(disc>0.){
        float t=-b-sqrt(disc);
        if(t<hit+.07 && t<front){
            vec3 N=(eye+t*ray-o)/radius;
            float blend=smoothstep(-.065,.065,hit-t);
            normal=mix(normal,N,blend);
            hit=min(t,hit);
        }
    }
    vec2 gap=floorP-o.xz+key.xz*o.y;
    shadow+=exp(-dot(gap,gap)/(radius*radius*1.64))*.59;
}
void clouds(vec2 floorP){
    for(int i=0;i<13;i++){
        float id=float(i),a=(id+.25*hash11(id))*TAU/13.+.17;
        vec2 d=polar(a);
        float wave=sin(clockA*2.-id*.36);
        float size=(.15+.34*hash11(id+11.))*(1.+.11*wave);
        float rad=(1.65+.36*hash11(id+24.)+.12*wave)*spread;
        vec3 o=vec3(d.x*rad,.74*size,d.y*rad);
        bubble(o,size,floorP);
        for(int j=0;j<9;j++){
            float k=float(j),seed=id*9.+k;
            float angle=.25*sin(clockA+id)+k*2.4+.5*hash11(seed);
            vec2 xz=rot2(angle)*d;
            float y=.44+.51*sin(angle*2.+clockA+id);
            vec3 off=vec3(xz.x,y,xz.y)*size*(.70+.51*hash11(seed+19.));
            float radius=size*(.26+.51*hash11(seed+84.));
            vec3 p=o+off;
            p.y=min(p.y,.85*radius+.39*size*(1.+sin(angle+clockA)));
            bubble(p,radius,floorP);

        }
    }
}
vec3 smoke(){
    vec3 p=eye+ray*hit,n=normalize(normal+vec3(1.e-6));
    vec3 l=normalize(vec3(0.,.55,0.)-p);
    float facing=max(0.,dot(n,-ray)),light=dot(l,n),fill=dot(n,key);
    float field=fbm2((p.xz+vec2(.62,-.46)*p.y)*8.+polar(clockA)*.32);
    vec3 eddy=p*7.+vec3(0.,sin(clockA),cos(clockA));
    vec3 warp=sin(eddy.yzx+1.3*cos(eddy.zxy))+ .45*sin(eddy.zxy*2.4+eddy);
    n=normalize(n+.22*warp);
    light=dot(l,n); fill=dot(n,key);
    float shade=.64*light+.39*fill+.25*n.y+.45*(field-.5);
    vec3 c=mix(vec3(.009,.004,.034),vec3(.049,.014,.153),smoothstep(-.25,-.19,shade));
    c=mix(c,vec3(.093,.022,.29),smoothstep(.14,.21,shade));
    c+=uviolet*.21*smoothstep(.43,.50,shade);
    c+=rose*(.21+.53*pulse)*smoothstep(.38,.76,light)*(.37+.83*field);
    c*=.37+.63*smoothstep(0.,.29,p.y);
    c+=vec3(.32,.12,.7)*smoothstep(.78,.96,fill)*.42;
    c+=vec3(1.7,.23,.79)*smoothstep(.03,.5,light)*(1.-smoothstep(.19,.63,facing));
    return mix(vec3(.004,.002,.015),c,smoothstep(.05,.29,facing));
}
vec3 flash;
void arc(vec3 a,vec3 b,float w,float endW,vec3 tint){
    vec3 e=raySegDist(eye,ray,a,b);
    if(e.z>hit)return;
    float width=mix(w,endW,e.y);
    vec3 color=hot(e.x,width,px)*tint;
    flash=max(flash,color+tint*rose*.42*exp(-e.x/(.02+3.*width)));
}
vec3 spine(float t){
    float z=t*2.54;
    float x=.216*sin(11.*t+.42*sin(clockA*2.))+.12*sin(28.*t+clockA);
    x+=.091*sin(t*91.+clockA*3.);
    return vec3(x*smoothstep(0.,.26,t),z,.18*sin(t*14.-clockA)*t);
}
void discharge(){
    flash=vec3(0.);
    vec3 a=vec3(0.);
    for(int i=1;i<=19;i++){
        float t=float(i)/19.;
        vec3 b=spine(t);
        float w=(.068+.034*pulse)*(1.-t);
        arc(a,b,w+.015,w+.002,vec3(1.));
        if(i%4==2 && i<17){
            vec3 start=b;
            float signX=(i==6 || i==10)?-1.:1.;
            for(int j=1;j<=6;j++){
                float f=float(j)/6.;
                vec3 endP=b+vec3(signX*f*(.77+.19*sin(clockA+t*17.)),.57*f+.117*sin(f*17.+clockA*2.+t*23.),.17*f);
                arc(start,endP,.024*(1.17-f),.023*(1.-f),vec3(.79,.57,1.));
                if(j==3){
                    vec3 split=endP+vec3(signX*.14,-.061,.08);
                    arc(endP,split,.008,.005,vec3(.78,.32,1.));
                    arc(split,split+vec3(signX*.21,.15+.09*sin(clockA*3.+t*31.),0.),.005,.0,vec3(.7,.4,1.));
                }
                start=endP;
            }
        }
        a=b;
    }
    for(int i=0;i<74;i++){
        float id=float(i),age=fract(phase*2.+hash11(id+84.));
        vec2 dir=polar(id*2.4+.21*hash11(id+91.));
        float velocity=(.56+1.94*hash11(id+32.))*spread;
        float high=.26+1.43*hash11(id+5.);
        vec3 speed=vec3(dir.x*velocity,4.*high*(1.-2.*age),dir.y*velocity);
        vec3 pos=vec3(dir.x*velocity,4.*high*(1.-age),dir.y*velocity)*age;
        float fade=smoothstep(0.,.09,age)*(1.-smoothstep(.68,1.,age));
        float w=(.004+.022*hash11(id+4.))*fade;
        arc(pos,pos-speed*min(.047,age*.4),w,.0,vec3(fade)*vec3(1.,.68,1.));
    }
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/max(1.,uResolution.y);
    phase=loopPhase();clockA=TAU*phase;
    pulse=.5+.5*cos(2.*clockA+1.3);
    spread=1.+.18*clamp(uOpen,0.,1.);
    eye=vec3(0.,4.7,6.6);
    vec3 target=vec3(0.,.49,0.);
    float fl=1.41;
    if(uCamMode==1){eye=vec3(.48,1.96,4.16);target=vec3(0.,.7,0.);fl=1.59;}
    if(uCamMode==2){eye=vec3(0.,8.6,1.35);target=vec3(0.);fl=1.34;}
    if(uCamMode==3)eye=vec3(6.6*sin(clockA),4.7,6.6*cos(clockA));
    if(uCamMode!=1)eye=target+(eye-target)*(1.+1.21*(spread-1.));
    vec3 forward=normalize(target-eye),right=normalize(cross(forward,vec3(0,1,0)));
    ray=normalize(forward*fl+right*uv.x+cross(right,forward)*uv.y);
    px=.75*length(eye)/(fl*max(1.,uResolution.y));
    key=normalize(uLightMode==2?vec3(.98,.13,.17):uLightMode==3?vec3(.12,.45,-1.):vec3(-.6,.82,.25));
    hit=min(50.,eye.y/max(-ray.y,.0001));
    vec2 floorP=eye.xz+ray.xz*hit;
    float floorT=hit;
    shadow=0.;front=hit;normal=vec3(0.);
    clouds(floorP);
    vec3 c=hit<floorT?smoke():arena(floorP,shadow);
    discharge();
    float d=length(cross(eye,ray));
    c+=flash*(.61+.54*pulse)+rose*exp(-d*3.)*(.54+pulse);
    c+=vec3(1.,.54,.81)*exp(-d*10.)*4.;
    c*=max(.3,1.-.61*dot(uv,uv));
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072))*.54);
    c=max(c,vec3(.003));
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    fragColor=vec4(.978*pow(min(c,vec3(1.)),vec3(1./2.2)),1.);
}

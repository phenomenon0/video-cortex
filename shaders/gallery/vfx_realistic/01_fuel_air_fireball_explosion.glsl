#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-realistic-lib-01-fuel-air-fireball-explosion
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
float hash13(vec3 p3) {
    uvec3 q = uvec3(ivec3(floor(p3))) * uvec3(1597334673u, 3812015801u, 2798796415u);
    uint n = (q.x ^ q.y ^ q.z) * 1597334673u;
    return float(n) * (1.0 / 4294967295.0);
}

float hash12(vec2 p2) {
    uvec2 q = uvec2(ivec2(floor(p2))) * uvec2(1597334673u, 3812015801u);
    uint n = (q.x ^ q.y) * 1597334673u;
    return float(n) * (1.0 / 4294967295.0);
}

float vnoise3(vec3 p) {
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
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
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

const mat3 OCT_ROT = mat3(
     0.00,  0.80,  0.60,
    -0.80,  0.36, -0.48,
    -0.60, -0.48,  0.64
);
float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = rot * p * 2.04 + vec2(17.3, -11.9);
        a *= 0.5;
    }
    return v;
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// 01 Fuel-air fireball | industrial stage
// Retains the original lattice fields and Quilez smooth minimum.
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
float age, height, spread, power, fade, scale;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float noise(vec3 p){return vnoise3(p)-.5;}

// The rising head pulls a column behind it. Roll the outer lip down
// relative to the faster-moving interior by backtracing a vortex ring.
vec3 flow(vec3 p){
    vec3 q=(p-vec3(.07*age,height,0))/spread;
    float r=length(q.xz);
    vec2 a=vec2(r-.77,q.y+.1);
    float angle=(.09+.26*age)*exp(-1.65*dot(a,a))*smoothstep(.0,.55,r);
    vec2 b=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*a-a;
    q.xz+=q.xz*b.x/max(.001,r);
    q.y+=b.y-.22*age;
    return q+vec3(0.,.47*age*(smoothstep(-1.5,-.4,p.y-height)-1.),0.);
}

float hull(vec3 p){
    vec3 q=(p-vec3(.07*age,height,0))/spread;
    float h=length(q*vec3(.83,1.16,1.))-.99;
    h=smin(h,length(q-vec3(-.92,-.12,.15))-.63,.23);
    h=smin(h,length(q-vec3(.93,-.22,-.05))-.55,.23);
    h=smin(h,length(q-vec3(-.21,.45,.03))-.6,.24);
    h=smin(h,length(q-vec3(.44,-.22,.57))-.56,.16);
    float r=length(p.xz-vec2(.055*p.y,0));
    h=mix(length(q*vec3(.84,1.,.94))-1.08,h,smoothstep(.19,1.04,age));
    float stem=length(vec2(r,max(p.y-height,0.)))-(.38+.22*exp(-sq(2.7*p.y))+.16*smoothstep(.7,1.7,p.y))*spread;
    float base=length(vec2(r*.67,p.y*1.8))-.54*spread;
    // A rolling ground skirt widens and thins as the plume lifts.
    float skirt=length(vec2(.48*(r-1.17*spread),p.y*1.28))-.16*spread;
    base=smin(base,skirt+.21*smoothstep(1.3,2.48,age),.17);
    return smin(h*spread,smin(base,stem,.14),.22);
}
vec3 cloud(vec3 p){
    float d=hull(p);
    if(d>.52)return vec3(0.);
    vec3 q=flow(p)*2.75+vec3(3.2,1.34,5.1);
    vec3 w=vec3(noise(q),noise(q+17.1),noise(q-9.4));
    q=OCT_ROT*(q+w*.64);
    float large=noise(q);
    float f=.55*large+.45*(abs(large)-.14);
    float a=.67;
    for(int i=0;i<5;i++){
        q=OCT_ROT*q*2.12+vec3(4.,-7.,11.);
        f+=a*(abs(noise(q))-.14);
        a*=.59;
    }
    float ground=1.-smoothstep(.06,.44,p.y);
    float depth=(.61*f+.19*w.y)*mix(1.,.44,ground)-d-.06;
    depth-=ground*.05;
    float density=smoothstep(-.028,.066,depth)*smoothstep(.0,.1,.52-d);
    float crown=(p.y-height)/spread;
    float heat=.31+1.28*w.z+.64*w.x-2.35*f+1.24*depth-.46*crown-.11*p.x;
    heat=mix(.04+.67*w.y-.65*f,heat,smoothstep(-1.18,-.51,crown));
    heat=max(heat,1.68-1.99*length(p*vec3(1.,.86,1.))/spread-f*.83+.75*w.z);
    heat+=.43*(1.-smoothstep(.28,1.25,age))-1.27*smoothstep(1.31,2.49,age)+.07*uOpen;
    float dust=ground*smoothstep(.62,1.14,length(p.xz));
    return vec3(density*(1.-.88*dust),heat-1.1*dust,depth);
}
vec3 fire(float x){
    float t=max(x,0.);
    float t2=t*t;
    return t2*vec3(5.8,1.67*t2,.22*t2*t2);
}
vec3 stage(vec3 ro,vec3 ray,float dist,bool ground){
    vec3 p=ro+ray*dist;
    vec2 st=ground?p.xz:p.xy;
    float stain=fbm2(st*1.3);
    float grit=vnoise2(st*150.);
    float chips=fbm2(st*27.);
    float wear=.52+.45*stain+.36*chips+.26*grit;
    vec3 c;
    if(ground){
        vec2 edge=abs(fract((st+vec2(.3,.13))/2.25)-.5)*2.25;
        float joint=smoothstep(.003,.018,min(edge.x,edge.y)+.007*(grit-.5));
        float r=length(st);
        float slope=(chips-.46)*.48+(grit-.5)*.088;
        vec3 ref=reflect(ray,normalize(vec3(slope,1.,(fbm2(st*18.+9.)-.45)*.25)));
        vec3 l=normalize(vec3(.0,.3,.0)-p);
        float spec=exp(-25.*sq(ref.x-l.x)-4.*sq(ref.y-l.y))*smoothstep(.0,.55,st.y);
        c=vec3(.013,.019,.028)*(1.-.71*sqrt(fade)*(1.-smoothstep(.0,1.6,r)));
        c+=power*vec3(1.,.27,.046)*(.21/(.36+r*r)+spec*.56);
        c*=wear*(.29+.71*joint);
    }else{
        vec2 bay=vec2(abs(fract((st.x+.68)/2.75+.5)-.5)*2.45,st.y);
        float post=smoothstep(.09,.108,bay.x);
        float seam=smoothstep(.002,.018,abs(fract(st.y/.94)-.5));
        float wash=exp(-sq((bay.x-1.38)*1.5)-sq((st.y-3.4)*.63));
        c=vec3(.009,.015,.024)*(.5+2.3*wash);
        c+=vec3(.042,.011,.002)*power*exp(-.12*sq(st.x)-.28*sq(st.y-height));
        float flange=smoothstep(.008,.014,abs(bay.x-.103));
        float ties=smoothstep(.012,.026,length(vec2(mod(st.x+.38,.76)-.38,mod(st.y,.94)-.47)));
        c*=wear*(.38+.62*post)*(.71+.29*seam)*(.49+.51*ties)*(.5+.5*flange)*(.3+.7*smoothstep(0.,.38,p.y));
    }
    return c+vec3(.002,.003,.004);
}
void main(){
    age=3.*fract((uTime+.22)/3.);
    scale=1.+.08*sat(uOpen);
    spread=.06+.92*(1.-exp(-2.9*age))+.039*age;
    height=.08+1.73*(1.-exp(-1.68*age))+.26*age-.22*smoothstep(.19,.46,age)*(1.-smoothstep(.46,.94,age));
    fade=smoothstep(.0,.13,age)*sq(1.-smoothstep(1.98,3.,age));
    power=uLightMode==1?0.:smoothstep(.0,.21,age)*(1.-smoothstep(1.08,2.29,age));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    bool closeup=uCamMode==1;
    vec3 ro=closeup?vec3(-.86,1.74,4.45):vec3(.0,1.04,6.8);
    vec3 aim=closeup?vec3(-.23,mix(.7,height*scale,smoothstep(.0,.5,age)*(1.-smoothstep(2.63,3.,age))),.0):vec3(0,1.62+.12*sat(uOpen),.0);
    vec3 fw=normalize(aim-ro),rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 rd=normalize(fw*(closeup?2.23:1.46)+rt*uv.x+cross(rt,fw)*uv.y);
    float wall=- (ro.z+5.6)/rd.z;
    float floorT=ro.y/max(.00001,-rd.y);
    float end=min(wall,floorT);
    vec3 bg=stage(ro,rd,end,floorT<wall);
    vec3 light=normalize(uLightMode==2?vec3(-1,.14,.07):uLightMode==3?vec3(.35,.48,-1.):vec3(-.6,.86,.32));
    vec3 key=uLightMode==1?vec3(.34):uLightMode==2?vec3(.16,.115,.088):uLightMode==3?vec3(.24,.30,.42):vec3(.058,.064,.076);
    float nearT=(ro.z-1.99*scale)/-rd.z;
    float farT=min(end,(ro.z+1.99*scale)/-rd.z);
    float dt=(farT-nearT)/192.;
    float T=1.;
    vec3 sum=vec3(0.);
    if(dt>0.)for(int i=0;i<192;i++){
        vec3 p=(ro+rd*(nearT+(float(i)+.5)*dt))/scale;
        vec3 v=cloud(p);
        if(v.x<.001)continue;
        float dark=.0;
        for(int j=1;j<=3;j++){
            float s=.05*float(j*j);
            vec3 b=p+light*s;

            dark+=cloud(b).x*float(j);
        }
        float shadow=exp(-1.16*dark-3.2*max(.0,v.z));
        vec3 scatter=key*shadow+vec3(.003,.003,.004);
        if(uLightMode!=1){
            scatter+=fire(min(1.55,v.y))*(1.-smoothstep(1.89,2.42,age));
            scatter+=vec3(.074,.015,.002)*power*exp(-2.*abs(p.y-height+.59)-.4*length(p.xz));
        }else scatter+=vec3(.045);
        float tau=exp(-v.x*fade*37.*dt);
        sum+=T*(1.-tau)*scatter;
        T*=tau;
        if(T<.008)break;
    }
    vec3 color=sum+T*bg;
    vec3 offset=ro-vec3(0,height*scale,0);
    color+=power*vec3(.088,.018,.002)*exp(-1.1*sq(length(cross(offset,rd))))*(.16+.84*T);
    // Short ember trails follow individual arcs from the pool. Integrate
    // a shutter interval along the trajectory, with cooling near landing.
    if(!closeup && uLightMode!=1 && uv.y<.16 && age<2.23){
        for(int j=0;j<84;j++){
            float id=float(j);
            float start=.11+1.02*hash12(vec2(id,19.));
            float life=.38+.7*hash12(vec2(id,9.));
            float t=sat((age-start)/life);
            float side=hash12(vec2(id,18.))>.5?1.:-1.;
            float dx=(.54+1.02*hash12(vec2(id,13.)))*side;
            float rise=4.9*life*life;
            vec3 at=vec3(.32*side+dx*t,rise*t*(1.-t)+.05,.4+.51*hash12(vec2(id,7.)));
            vec3 dir=vec3(dx,rise*(1.-2.*t),0.);
            vec3 err=cross((at*scale-ro),rd);
            vec3 axis=cross(dir*scale,rd);
            err-=axis*clamp(dot(err,axis)/max(dot(axis,axis),.001),-.006,.006);
            float r=max(.003,2.5/uResolution.y);
            float glow=exp(-dot(err,err)/(r*r))*smoothstep(.0,.24,t)*(1.-smoothstep(.46,1.,t));
            color+=vec3(1.8,.49,.042)*glow*(.18+.82*T);
        }
    }
    color*=1.-.42*dot(uv,uv);
    color=pow(.964*(color*(2.51*color+.03))/(color*(2.43*color+.59)+.14),vec3(1./2.2));
    if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    fragColor=vec4(color,1);
}

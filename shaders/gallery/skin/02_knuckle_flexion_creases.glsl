#version 300 es
// Study 02 | Knuckle flexion creases
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-skin-lib-02-knuckle-flexion-creases
// Hash without Sine, David Hoskins. ACES fit, Krzysztof Narkowicz.
// See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = m * p * 2.04 + vec2(13.7, 29.3);
        a *= 0.5;
    }
    return s;
}

float flex,angle,ca,sa,px;
const float R=.51;
// Circular hinge and tangent shafts. Relative to the center of the joint.
vec3 frame(vec3 p,float id){
    p-=vec3(-.225*id-.132*id*id,-abs(id)*(.158+.084*flex),id*.808);
    float tilt=id*(.073+.06*flex);
    p.xy=mat2(cos(tilt),sin(tilt),-sin(tilt),cos(tilt))*p.xy;
    p.y+=abs(id)*.017;
    float x=abs(p.x);
    float s=x*ca-(p.y+R)*sa;
    if(s>0.)return vec3(sign(p.x)*(s+R*angle),p.z,x*sa+(p.y+R)*ca-R);
    return vec3(sign(p.x)*R*atan(x,max(.00001,p.y+R)),p.z,length(vec2(x,p.y+R))-R);
}
float body(vec3 q){
    float s=q.x;
    float joint=g((s+.028)/.325);
    float fat=1.-.079*tanh(1.85*s)+.035*g((s-.65)/.29);
    float w=.315*fat+.056*joint;
    float h=.277*fat+.039*joint+.025*g((abs(s)-.52)/.32);
    float y=q.z-.021*joint;
    float dorsal=smoothstep(.08,.255,y);
    float bone=(.034*g((abs(q.y)-.121)/.103)+.017*g(q.y/.09))*g((s+.035)/.18);
    float tendon=.013*g(q.y/.09)*g((s+.4)/.56);
    float palm=(.028+.022*flex)*g((s-.025)/.066)*(1.-smoothstep(-.23,-.07,y));
    return (length(vec2(q.y/w,y/h))-1.)*h-dorsal*(bone+tendon)+palm;
}
vec2 scene(vec3 p){
    float id=clamp(floor(p.z/.808+.5),-1.,1.);
    float d=body(frame(p,id));
    float j=id+sign(p.z-id*.808);
    if(abs(j)<=1. && abs(p.z-id*.808)>.195){
        float b=body(frame(p,j));if(b<d)return vec2(b,j);
    }
    return vec2(d,id);
}
vec2 uvSkin(vec3 q){
    return vec2(q.x,atan(q.y,max(q.z,-.16)+.00001)*.342);
}
// Independent transverse creases. Return height and valley occlusion.
vec2 lineFold(float x,float width,float weight){
    float t=x/width;
    return weight*vec2(.0037*g(t*.34)-.009*g(t*.79)-.004*g(t*1.95),g(t*1.38));
}
vec2 folds(vec2 uv,float id){
    uv.y=uv.y*(1.+.13*id)+.037*id;
    uv.x=uv.x*(1.+.17*id)+.068*id*uv.y+.021*id*sin(uv.y*18.);
    vec2 seed=uv+id*4.;
    float y=uv.y;
    float x=uv.x+.022*(vnoise(seed*9.)-.5)+.007*(vnoise(seed*35.)-.5)+.034*y;
    float t=sq(y/.40);
    float a=1.-smoothstep(.17,.43,abs(y+.02));
    float b=1.-smoothstep(.11,.37,abs(y-.038));
    vec2 f=lineFold(x+.083-.094*t,.016,b*(1.-.7*abs(id)))
          +lineFold(x-.039+.071*t,.012,a*(.86-.38*id))
          +lineFold(x+.182-.146*t+.045*y,.019,a*(.87+.44*id))
          +lineFold(x-.149+.147*t-.092*y,.017,b)
          +lineFold(x+.278-.164*t-.11*y,.013,.6*g((y-.138)/.246))
          +lineFold(x-.247+.17*t+.09*y,.012,.63*g((y+.095)/.272))
          +lineFold(x+.129+.135*y,.008,.51*g((y+.08)/.14))
          +lineFold(x-.092-.16*y,.009,.43*g((y-.045)/.127))
          +lineFold(x+.368-.13*t,.008,.28*g((y+.08)/.24));
    f+=lineFold(x+.052+.23*y-.09*t,.006,.47*g((y-.114)/.171))
      +lineFold(x-.015+.26*y,.005,.55*g((y+.08)/.113))
      +lineFold(x-.205-.17*y,.006,.47*g((y+.092)/.168))
      +lineFold(x+.236+.19*y,.007,.55*g((y+.11)/.166))
      +lineFold(x-.109+.076*t,.010,.66*abs(id)*b);
    return f*(.76-.46*flex)*(.41+1.03*vnoise(seed*vec2(16.,9.)));
}
float surface(vec3 p,float id){
    vec3 q=frame(p,id);
    return body(q)-folds(uvSkin(q)+vec2(.035*id,0),id).x*smoothstep(.015,.16,q.z);
}
float pores(vec2 p){
    vec2 i=floor(p),f=fract(p);
    float m=4.,n=4.;
    for(int a=-1;a<=1;a++)for(int b=-1;b<=1;b++){
        vec2 j=vec2(a,b);
        vec2 r=j+.08+.84*hash22(i+j)-f;
        float d=dot(r,r);
        n=min(n,max(m,d));m=min(m,d);
    }
    return .55*smoothstep(.0,.19,n-m)-.87*exp(-m*47.);
}
float grain(vec2 u){
    vec2 p=u*vec2(62.,43.);
    p+=.65*vec2(vnoise(p*.72),vnoise(p*.63+33.));
    float a=vnoise(p*.34+17.);
    u+=.0026*vec2(vnoise(u*96.),vnoise(u*88.+8.));
    float fissure=g((vnoise(mat2(17.,-32.,11.,46.)*u+.24*a)-.52)*13.);
    float crossLine=g((vnoise(mat2(-16.,41.,-8.,38.)*u+.33*a)-.48)*14.);
    return (.07+.21*a)*pores(p)+.42*vnoise(u*244.)+.21*vnoise(u*386.)+.39*vnoise(u*111.)
           +.47*vnoise(p)-.39*fissure*a-.32*crossLine*(1.-a);
}
vec3 shade(vec3 p,float id,vec3 v){
    vec3 q=frame(p,id);
    vec2 u=uvSkin(q)+vec2(.035*id,0);
    vec2 uv=u+id*3.8;
    float e=.0012;
    vec2 k=vec2(1,-1);
    vec3 n=normalize(k.xyy*surface(p+k.xyy*e,id)+k.yyx*surface(p+k.yyx*e,id)+
                     k.yxy*surface(p+k.yxy*e,id)+k.xxx*surface(p+k.xxx*e,id));
    float phi=clamp(q.x/R,-angle,angle)+id*(.073+.06*flex);
    vec3 tx=vec3(cos(phi),-sin(phi),0);
    vec3 ty=cross(tx,n);
    float h=max(px*.78,.00075);
    vec2 dx=vec2(h,0);
    vec2 slope=vec2(grain(uv+dx)-grain(uv-dx),grain(uv+dx.yx)-grain(uv-dx.yx));
    vec3 ns=normalize(n-(tx*slope.x+ty*slope.y)*(.00063/h));
    float fold=sat(folds(u,id).y*smoothstep(.015,.16,q.z));
    float blood=fbm2(uv*6.+32.);
    float stain=fbm2(uv*22.);
    float blush=g(q.x/.41)*smoothstep(.0,.17,q.z);
    float pale=flex*blush*g(q.x/.18)*g(u.y/.24);
    vec3 skin=vec3(.465,.199,.127)*mix(vec3(.84,.66,.55),vec3(1.13,1.29,1.4),blood);
    skin*=.63+.73*stain+.064*(vnoise(uv*224.)-.5);
    // Fine capillary colour variations are carried with the dorsal surface.
    float vessel=g((fbm2(uv*12.+15.)-.46)*32.);
    skin.gb*=1.-.066*vessel*blush;
    float freckles=smoothstep(.65,.94,vnoise(uv*66.)) * smoothstep(.50,.84,vnoise(uv*13.));
    skin*=1.-vec3(.156,.22,.25)*freckles;
    skin*=mix(vec3(1),vec3(.98,.71,.73),blush);
    skin+=pale*vec3(.14,.133,.078);
    skin*=1.-vec3(.29,.46,.51)*fold;
    vec3 l=normalize(vec3(-.86,.82,-.53));
    if(uLightMode==2)l=normalize(vec3(-1,.19,.08));
    if(uLightMode==3)l=normalize(vec3(-.14,.24,-1));
    float ao=1.,shadow=1.;
    for(int i=1;i<=5;i++){
        float r=.022*float(i*i);
        ao-=.135*sat(1.-scene(p+n*r).x/r);
    }
    for(int i=1;i<=10;i++){
        float t=.012*float(i*i);
        shadow=min(shadow,sat(3.*scene(p+n*.014+l*t).x/t));
    }
    float nl=dot(mix(n,ns,.56),l);
    vec3 wrap=vec3(.49,.25,.18);
    vec3 diffuse=max(vec3(0),(nl+wrap)/(1.+wrap));
    vec3 light=vec3(.16,.182,.21)+vec3(.085,.087,.1)*n.y+diffuse*(.16+.92*shadow);
    vec3 H=normalize(l+v);
    float spec=.162*pow(sat(dot(ns,H)),48.)+.039*pow(sat(dot(ns,H)),11.);
    vec3 c=skin*light*ao*ao+spec*shadow*ao*(1.-fold);
    c+=vec3(.14,.175,.21)*pow(1.-sat(dot(ns,v)),4.)*ao*sat(n.y+.5);
    return c*(1.-.43*abs(id));
}
vec3 render(vec2 pos){
    vec2 uv=(pos-.5*uResolution)*px;
    float el=uCamMode==1?1.21:.91;
    vec3 v=vec3(.15,sin(el),cos(el));v=normalize(v);
    vec3 right=normalize(cross(vec3(0,1,0),v)),up=cross(v,right);
    uv=mat2(.96314,.269,-.269,.96314)*uv;
    vec3 ro=vec3(0,.205,0)+uv.x*right+uv.y*up+v*2.;
    float t=1.24,previous=t;
    for(int i=0;i<230;i++){
        vec3 p=ro-t*v;
        vec2 d=scene(p);
        if(d.x<.025)d.x=surface(p,d.y);
        if(d.x<.00022){
            if(d.x<0.){
                float lo=previous,hi=t;
                for(int j=0;j<5;j++){
                    float mid=.5*(lo+hi);
                    if(surface(ro-mid*v,d.y)<0.)hi=mid;else lo=mid;
                }
                p=ro-hi*v;
            }
            return shade(p,d.y,v);
        }
        previous=t;
        t+=d.x*(d.x<.025?.36:.69);
        if(t>4.25)break;
    }
    return vec3(.009,.012,.016)*(.65+.34*uv.y);
}
void main(){
    flex=mix(.5+.5*cos(6.2831853*fract(uTime/3.)+.55),1.,sat(uOpen));
    angle=.105+.499*flex;sa=sin(angle);ca=cos(angle);
    px=(uCamMode==1?.63:1.33)/min(uResolution.y,.75*uResolution.x);
    vec3 c=.5*(render(gl_FragCoord.xy+vec2(.23,-.18))+render(gl_FragCoord.xy-vec2(.23,-.18)));
    c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(1./2.2)),1);
}

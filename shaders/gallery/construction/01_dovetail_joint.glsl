#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-01-dovetail-joint
// Through dovetails | maple drawer side and walnut pin board.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
out vec4 fragColor;
float travel,px;
const float H=2.34;
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.11369,.13787));
    q+=dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float grainNoise(vec2 p){return .58*noise(p)+.29*noise(p*2.13+7.)+.13*noise(p*4.43-3.);}
float sq(float a){return a*a;}
// Rounded intersection. Both supporting planes remain at their design dimensions.
float meet(float a,float b,float r){
    vec2 q=vec2(a,b)+r;
    return min(max(q.x,q.y),0.)+length(max(q,0.))-r;
}
// The four tails flare 1:7. Only the maple translates, normal to its broad face.
vec2 parts(vec3 p){
    float h=abs(p.y-1.17)-1.17;
    float y=abs(p.y-.585*(clamp(floor(p.y/.585),0.,3.)+.5));
    float flank=(y-.154-(p.x-.42)/7.)*.98994949;
    float profile=min(p.x-.42,meet(flank,p.x-.93,.006));
    float maple=meet(meet(max(profile,-1.48-p.x),h,.011),abs(p.z-travel-.26)-.26,.009);
    float pin=meet(-flank+.0016,p.z-.52,.006);
    float walnut=meet(meet(abs(p.x-.675)-.255,h,.011),max(-2.12-p.z,min(p.z,pin)),.006);
    return vec2(maple,walnut);
}
float scene(vec3 p){vec2 d=parts(p);return min(d.x,d.y);}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1.,-1.);
    const float e=.00022;
    return normalize(k.xyy*scene(p+e*k.xyy)+k.yyx*scene(p+e*k.yyx)+
                     k.yxy*scene(p+e*k.yxy)+k.xxx*scene(p+e*k.xxx));
}
float shadow(vec3 p,vec3 l){
    float v=1.,t=.006;
    for(int i=0;i<56;i++){
        vec3 q=p+l*t;
        if(q.y>H+2. || t>12.)break;
        float d=scene(q);
        v=min(v,max(3.4*d/t,smoothstep(H,H+1.6,q.y)));
        if(v<.005)break;
        t+=max(.003,d*.96);
    }
    return smoothstep(0.,1.,v);
}
float ambient(vec3 p,vec3 n){
    float a=1.;
    for(int i=0;i<5;i++){
        float s=.009*exp2(1.65*float(i));
        float d=scene(p+n*s);
        a-=.175*clamp(1.-d/s,0.,1.);
    }
    return a;
}
// Coordinates follow the board through all cuts, including the end grain.
// The pith runs outside the stock. Runout brings the arched rings through the face.
vec3 timber(vec3 g,vec3 n,vec3 halfV,bool maple,out float gloss){
    float end=abs(n.x);
    float x=g.x;
    float y=g.y-(maple?.58:1.35);
    float flow=noise(vec2(x*.97,y*2.6)+14.)-.5;
    float curl=sin(x*32.+4.*noise(vec2(x*1.6,y*2.))+1.4*y);
    float ripple=maple?.006*curl:0.;
    vec2 section=vec2(y+.046*x+.046*sin(x*2.+2.)+.025*flow,
        g.z+(maple?1.82:1.42)+.065*x+.034*sin(2.8*x)+.062*flow+ripple);
    float r=length(section);
    float angle=atan(section.x,section.y);
    float band=r+.009*(noise(vec2(angle*29.,r*13.))-.5)+.002*noise(vec2(x*7.,y*18.));
    float ring=band*(maple?17.:13.)+1.35*noise(vec2(r*4.,3.))+.24*noise(vec2(r*19.,8.));
    float late=smoothstep(.36,.89,fract(ring))*(1.-smoothstep(.89,1.,fract(ring)));
    float tone=noise(vec2(ring*1.03,7.))-.5;
    // Fine fibres deviate together around local changes in grain direction.
    float deflect=.028*(noise(vec2(x*1.8,y*5.))-.5)+.006*(noise(vec2(x*5.,y*18.))-.5);
    float fibreY=deflect+(section.x*.88+section.y*.42)+.01*noise(vec2(x*2.,y*10.));
    vec2 strands=vec2(x*3.,fibreY*94.);
    float strand=noise(strands)-.5;
    float hair=noise(strands*vec2(3.5,2.3))-.5;
    float vessel=smoothstep(.66,.92,noise(vec2(x*14.,fibreY*166.)))*(.35+.65*late);
    float pores=smoothstep(.61,.90,noise(section*151.));
    float ray=smoothstep(.69,.89,noise(vec2(angle*326.,r*16.+x*9.)));
    float fine=mix(vessel,pores,end);
    float fleck=noise(vec2(x*39.,fibreY*244.))-.5;
    float resolved=1.-smoothstep(.003,.013,px);
    float density=.22*fleck*resolved+(maple?.33:.64)*tone-(late-.32)*(maple?.18:.31)
                 +.18*strand+.18*hair*resolved-(maple?.27:.52)*fine+.21*ray;
    float figure=noise(vec2(x*.84,band*6.))-.5;
    vec3 c=maple?vec3(.61,.388,.215):vec3(.205,.069,.027);
    c*=exp(vec3(.86,1.,1.23)*(density+figure*.62));
    c*=1.-end*(.27+.18*late);
    // Directional sheen of corrugated fibres beneath a rubbed oil finish.
    float tilt=.06+.093*cos(x*2.8)+.065*flow+(maple?.18:0.)*curl;
    float flash=exp(-sq((halfV.x+tilt*halfV.z)/.32));
    gloss=(.6+strand*.55+.54*hair*resolved-.34*fine*resolved+.32*flash+.25*fleck*resolved)*(1.-.6*end);
    return c*(.92+.26*flash);
}
vec3 finishColor(vec3 c){
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
vec3 render(vec2 frag){
    vec3 eye=normalize(vec3(.88+.20*travel,.65+.08*travel,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 target=uCamMode==1?vec3(.71,1.17,.28):vec3(-.08,1.045,-.53);
    target.z+=.50*travel;
    vec2 uv=(frag-.5*uResolution)*px;
    vec3 ro=target+eye*7.+uv.x*right+uv.y*up;
    vec3 a=(ro-vec3(.94,2.35,.53+travel))/eye,b=(ro-vec3(-1.49,0.,-2.13))/eye;
    float t=max(a.x,max(a.y,a.z)),stop=min(b.x,min(b.y,b.z));
    bool hit=false;
    vec2 d=vec2(1.);
    for(int i=0;i<156;i++){
        if(t>stop)break;
        d=parts(ro-eye*t);
        float dist=min(d.x,d.y);
        if(dist<.00014){hit=true;break;}
        t+=dist*.98;
    }
    vec3 p=ro-eye*(hit?t:b.y);
    vec3 light=vec3(-2.6,5.,3.6);
    if(uLightMode==2)light=vec3(4.,2.65,.95);
    if(uLightMode==3)light=vec3(-1.,4.,-4.);
    vec3 l=normalize(light-p);
    if(!hit){
        float pool=exp(-.135*dot(p.xz+vec2(1.6,.6),p.xz+vec2(1.6,.6)));
        float tooth=.54*grainNoise(p.xz*3.)+.26*noise(p.xz*47.)+.20*noise(p.xz*131.);
        float contact=1.-.81*exp(-8.*max(scene(p),0.));
        float vis=shadow(p+vec3(0,.001,0),l);
        return finishColor(vec3(.043,.055,.061)*(.33+.88*pool)*(.59+.82*tooth)*contact*(.30+.70*vis));
    }
    vec3 n=normalAt(p),h=normalize(eye+l);
    bool maple=d.x<d.y;
    float gloss;
    vec3 c=timber(maple?p-vec3(0,0,travel):p.zyx,maple?n:n.zyx,maple?h:h.zyx,maple,gloss);
    float ao=ambient(p,n)*(.58+.42*smoothstep(0.,.25,p.y));
    float vis=shadow(p+n*.001,l);
    vec3 fill=normalize(vec3(3.4,3.6,-1.9)-p);
    float direct=max(dot(l,n),0.)*vis*28./dot(light-p,light-p);
    float side=max(dot(fill,n),0.)*shadow(p+n*.001,fill);
    vec3 diffuse=c*(vec3(.21,.235,.26)*ao*ao+vec3(1.16,1.08,1.01)*direct+
                    vec3(.69,.76,.86)*side*(.62+.23*p.y));
    vec3 refl=reflect(-eye,n);
    float spec=pow(max(0.,dot(n,h)),42.)*vis+pow(max(0.,dot(n,normalize(eye+fill))),28.)*side;
    // Reflection from a long diffuser at the eased arrises.
    float edge=1.-smoothstep(.87,1.,max(max(abs(n.x),abs(n.y)),abs(n.z)));
    float strip=smoothstep(.012,.09,p.y)*edge*(.042+.19*pow(max(0.,dot(refl,normalize(vec3(.8,.1,.7)))),5.));
    float rim=pow(max(0.,dot(refl,normalize(vec3(-.8,.45,-.4)))),14.);
    return finishColor((diffuse+gloss*(.16*spec+.17*rim+.006+strip))*ao);
}
void main(){
    float wave=.5+.5*cos(6.28318530718*fract((uTime+.30)/3.));
    travel=.93*mix(smoothstep(.03,.98,wave),1.,clamp(uOpen,0.,1.));
    px=max(5.05/uResolution.x,3.79/uResolution.y)*(uCamMode==1?.39:1.);
    vec2 a=vec2(.375,.125),b=vec2(-.125,.375);
    vec2 f=gl_FragCoord.xy;
    fragColor=vec4(.25*(render(f-a)+render(f+a)+render(f-b)+render(f+b)),1.);
}

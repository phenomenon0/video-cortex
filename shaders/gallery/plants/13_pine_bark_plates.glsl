#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-13-pine-bark-plates
// Ponderosa pine | radial expansion and shedding of the outer bark
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    return .56*noise2(p)+.28*noise2(p*2.07+11.)+.16*noise2(p*4.13-5.);
}
struct Plate{float gap;vec2 local;vec2 id;};
Plate fracture(vec2 g){
    float a=9.,b=9.;vec2 chosen=vec2(0),loc=vec2(0);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(g)+vec2(i,j);
        vec2 v=g-id-.5-.71*(vec2(hash(id),hash(id+7.))-.5);
        float d=dot(v,v);
        if(d<a){b=a;a=d;chosen=id;loc=v;}else b=min(b,d);
    }
    return Plate((b-a)/max(.35,sqrt(b)+sqrt(a)),loc,chosen);
}
float f(vec2 p){return fbm(p)-.5;}
struct Bark{float h,top,layer,age,lip;};
Bark bark(vec2 p){
    vec2 w=p+vec2(.27*f(p*vec2(3,1.7)),.20*f(p*4.+81.));
    w+=.069*vec2(f(p*12.),f(p*13.+14.))+.018*vec2(f(p*49.),f(p*51.+8.));
    vec2 q=w*vec2(2.83,1.16)+vec2(19,7);
    Plate a=fracture(q);
    float width=.028+.152*f(w*vec2(6,2))+.064*f(w*27.);
    // Keep both plate-specific fields below the rupture line at ownership changes.
    float d=a.gap-max(.017,width);
    float age=hash(a.id+27.);
    float top=smoothstep(-.017,.06,d);
    float shoulder=smoothstep(-.02,.23,d+.11*f(p*22.));
    float base=.020*top+(.022+top*(.022*age+.017*a.local.x))*shoulder;
    // Stringy remnants on the floor and broken steps along exposed walls.
    float splinter=f(w*vec2(72,11))+.46*f(p*vec2(171,48));
    base+=(1.-top)*(.018*splinter+.008*smoothstep(.05,.13,splinter));
    // Smaller shear cracks die out where the outer lamina is missing.
    Plate flake=fracture(w*vec2(7.1,3.9)+.085*f(p*40.)+a.id);
    float chip=hash(flake.id+19.);
    float sub=smoothstep(.001,.074,flake.gap+.06*f(p*68.));
    float presence=smoothstep(.13,.59,.44+f(w*4.)+.39*f(p*20.));
    float layer=sub*presence;
    float peel=2.8*f(w*vec2(6,4)+a.id)+1.6*f(w*vec2(13,9))+
               .41*f(p*50.)+.16*f(p*164.)+5.*min(d,.26)+.42*sub;
    float lip=smoothstep(.0,.11,fract(peel));
    float curl=lip*(1.-smoothstep(.11,.39,fract(peel)));
    float sheet=floor(peel)+lip;
    float height=base+top*(.005*sheet+.002*curl+.012*f(w*vec2(22,6))
                   +layer*(.006+.012*chip+.006*flake.local.y))+
                 .009*f(w*vec2(44,13))+.003*f(p*78.);
    return Bark(height,.55*top+.45*shoulder,sheet*.33+layer*chip,age,curl);
}
vec3 film(vec3 x){
    return sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));
}
void main(){
    float pix=(uCamMode==1?.8:2.)/uResolution.y;
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*pix;
    Bark b=bark(p);
    vec2 fibre=p+vec2(.045*f(p*vec2(9,5))+.009*f(p*35.)+.002*f(p*96.),0.);
    float strand=f(fibre*vec2(194,46))*(.78+.85*f(p*19.));
    float grit=f(p*320.);
    float splitMask=smoothstep(.21,.41,f(fibre*vec2(98,10))+.28*strand);
    float h=b.h+.003*strand+.0013*grit-.004*splitMask;
    float e=max(.001,pix*.62);
    vec2 dx=vec2(e,0.);
    vec2 slope=vec2(bark(p+dx).h-bark(p-dx).h,bark(p+dx.yx).h-bark(p-dx.yx).h)/(2.*e);
    float fine=h-b.h;
    vec3 n=normalize(vec3(-slope-vec2(dFdx(fine),dFdy(fine))/pix,1.));
    float phase=6.2831853*fract(uTime/3.);
    float arc=1.23*cos(phase);
    vec3 l=normalize(vec3(sin(arc),cos(arc),.56+.24*sin(phase)));
    if(uLightMode==2)l=normalize(vec3(-1,.23,.21));
    if(uLightMode==3)l=normalize(vec3(.32,-1,.14));
    float shadow=1.;
    for(int i=0;i<18;i++){
        float t=.003*exp2(.355*float(i));
        float delta=b.h+.002+t*(l.z+.19*p.x*l.x)-bark(p+l.xy*t).h;
        shadow=min(shadow,smoothstep(-.002-.21*t,.002+.21*t,delta));
    }
    float weather=smoothstep(.40,.93,b.age*.36+.18*b.layer+.18+f(p*4.));
    vec3 face=mix(vec3(.33,.129,.062),vec3(.225,.173,.137),weather);
    face*=1.+.62*strand+.55*grit+.32*b.lip-.48*splitMask+.58*f(fibre*vec2(66,18));
    vec3 albedo=mix(vec3(.169,.085,.055)*(1.+strand+.58*grit),face,b.top);
    float ao=.55+.45*b.top;
    // The trunk turns slightly away from the light towards either margin.
    n=normalize(vec3(n.x+.19*p.x*n.z,n.y,n.z-.19*p.x*n.x));
    vec3 c=albedo*ao*(vec3(.19,.23,.29)*(.7+.3*n.z)+
                vec3(1.06,.96,.87)*shadow*max(dot(n,l),0.));
    c=film(c+.002);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-08-shoreline-swash-and-retreat
// Swash over shell sand, from the high-water stain to the next incoming bore.
// uResolution: framebuffer dimensions in pixels. Optional uTime: seconds (default 0).
precision highp float;
precision highp int;
uniform int uLightMode, uCamMode;
uniform float uLoop;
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
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
float px;
vec3 sun;
float sq(float x){return x*x;}

mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec2 grad(float h){return vec2(dFdx(h),dFdy(h))/px;}
vec2 curlField(vec2 q){return vec2(terrain(q),terrain(q+36.17))-.5;}
const vec2 hinge=vec2(.342,-.765);
float boundary(vec2 p){
    float r=length(p),a=atan(p.x,p.y+1e-7);
    float edge=.201*(1.-.27*a*a+.014*cos(43.*a)+.006*sin(96.*a));
    float fan=max(r-edge,(abs(a)-1.04+.13*r)*r);
    return min(fan,max(abs(p.x)-.052,abs(p.y-.012)-.012+.13*abs(p.x)));
}
vec3 scallop(vec2 p,vec3 bg){
    mat2 R=rot(.59);
    vec2 q=R*(p-hinge);
    float d=boundary(q),r=length(q),a=atan(q.x,q.y+1.e-7);
    float rib=cos(43.*a),growth=r+.0022*rib+.002*noise2(q*88.);
    float h=.057*sqrt(max(0.,1.-sq((r-.094)/.11)))*smoothstep(-.005,.081,-d)
         +(.003*rib-.0008*cos(86.*a)+.00038*sin(1350.*growth))*smoothstep(.014,.137,r)*smoothstep(0.,.01,-d);
    vec3 n=normalize(vec3(-grad(h),1.));
    float shadow=boundary(q+R*sun.xy*.030);
    bg*=.36+.64*smoothstep(-.006,.014,min(shadow,d*.7));
    float pattern=terrain(vec2(6.*a,growth*54.))+.11*sin(growth*252.)+.065*rib;
    pattern=mix(.6,pattern,smoothstep(.0,.063,r));
    vec3 lime=mix(vec3(.32,.063,.024),vec3(1.2,.84,.54),smoothstep(.30,.69,pattern+.14*r));
    lime=mix(lime,vec3(1.,.68,.43),.68*smoothstep(.167,.204,r));
    vec3 c=lime*(.19+max(dot(n,sun),0.))*(.78+.22*noise2(q*460.));
    return mix(bg,c,smoothstep(-px,px,-d));
}
// Beach lag. Sort broken shell and darker minerals along the last strandline.
vec3 chips(vec2 p,float scale,float density,vec3 base){
    vec2 uv=p*scale,id=floor(uv),q=fract(uv)-.5;
    float seed=hash(id+71.);
    q-=.39*(vec2(hash(id),hash(id+23.))-.5);
    mat2 R=rot(6.28*hash(id+38.));
    float size=.062+.16*sq(hash(id-7.));
    vec2 s=R*q/size;
    s.x+=.22*s.y*s.y;
    s.y*=1.+1.5*seed;
    float d=length(s)-1.+.24*(noise2(uv*8.)-.5);
    float w=px*scale/size;
    float amount=smoothstep(.0,.12,density-hash(id+91.));
    vec3 n=normalize(vec3(transpose(R)*s,sqrt(max(.01,1.-dot(s,s)))));
    vec3 stone=mix(vec3(.063,.034,.022),vec3(.89,.69,.46),seed*seed);
    base*=1.-.62*amount*(1.-smoothstep(.1,.64+w,d+dot(n.xy,sun.xy)*.54));
    return mix(base,stone*(.23+max(dot(sun,n),0.)),amount*(1.-smoothstep(-w,w,d)));
}
float swell(vec2 q,float t){
    q+=.15*curlField(q*2.5+.29*vec2(sin(t),cos(t)));
    float h=.007*sin(14.*q.y+2.*t+4.8*terrain(q*3.));
    h+=.003*sin(17.*q.x+18.*q.y+2.*t+5.*terrain(q*4.));
    h+=.0036*sin(26.*q.y-8.*q.x+3.*t+4.*terrain(q*6.+.23*vec2(sin(t),cos(t))));
    h+=.0021*sin(52.*q.y+19.*q.x+5.*t+7.*terrain(q*10.));
    return h+.0016*(terrain(q*54.+vec2(sin(t),cos(t)))-.5);
}
// Air pockets in the draining sheet, weighted by a different radius at each site.
float pockets(vec2 p){
    vec2 f=fract(p),i=floor(p);
    float m=1.;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        vec2 k=vec2(x,y),id=i+k;
        vec2 v=k+.17+.66*vec2(hash(id+7.),hash(id-12.))-f;
        m=min(m,length(v)-.37*hash(id+17.));
    }
    return m;
}
void main(){
    float zoom=uCamMode==1?.41:1.;
    px=2.*zoom/min(uResolution.x,uResolution.y);
    vec2 p=frame()*zoom+(uCamMode==1?vec2(.386,-.461):vec2(0));
    sun=normalize(uLightMode==2?vec3(.95,.18,.29):uLightMode==3?vec3(.1,1.,.44):vec3(-.73,.44,.71));
    float t=6.2831853*fract(uTime/3.);
    vec2 q=rot(.35)*p;
    float beach=q.y+.24*(terrain(vec2(q.x*1.75,.8))-.5)+.083*(terrain(6.*q)-.5);
    float phase=t-1.18+.51*sin(3.4*q.x)+.23*noise2(vec2(q.x*3.,1.));
    float reach=.33*cos(phase)+.042*sin(2.*phase);
    float d=beach-reach;
    vec2 flow=q-vec2(.037*sin(phase),.54*reach+.46*.33*cos(t-.96));
    flow+=.081*curlField(5.*flow+.22*vec2(cos(t),sin(t)))+.009*curlField(32.*flow);
    d+=.096*(terrain(flow*12.)-.5)+.013*(noise2(flow*135.)-.5);
    // The accumulated sand beneath the valve arrests the very last film.
    float bank=length(p-vec2(.406,-.66));
    float shore=beach-.062*(1.-smoothstep(.12,.255,bank));
    d+=shore-beach;
    float depth=smoothstep(.0,.92,d);
    float h=swell(q,t);
    vec2 e=vec2(.0023,0.);
    vec2 slope=rot(-.35)*(vec2(swell(q+e,t),swell(q+e.yx,t))-h)/e.x;
    vec2 bed=p-.082*slope*depth;
    float lag=exp(-sq((beach+.48+.11*(terrain(q*9.)-.5))/.079));
    float fine=noise2(bed*503.),coarse=terrain(bed*122.);
    float grit=.56*fine+.44*coarse+.19*(noise2(rot(.43)*bed*903.)-.5);
    vec3 sand=vec3(.57,.325,.151)*(.45+grit+.21*terrain(bed*12.));
    sand*=1.-.54*smoothstep(.69,.9,grit);
    sand=chips(bed,77.,.22+.64*lag,sand);
    sand=chips(rot(1.1)*bed,24.,.091+.33*lag,sand);
    float wet=smoothstep(-.56,-.393,beach+.058*(terrain(q*32.)-.5));
    sand*=mix(vec3(1.),vec3(.36,.41,.46),wet);
    sand=scallop(bed,sand);
    vec3 n=normalize(vec3(-slope,1.));
    float caustic=exp(-20.*abs(terrain(13.*q+.23*slope)-.51));
    vec3 water=mix(sand*(.82+.65*caustic*smoothstep(.015,.28,d)),vec3(.002,.079,.095),1.-exp(-vec3(6.,3.,2.4)*depth));
    water+=vec3(.032,.105,.13)*smoothstep(-.17,.28,n.y-.57*n.x)*(.2+depth);
    water+=4.6*pow(max(0.,dot(n,normalize(sun+vec3(0,0,1)))),155.)*smoothstep(.01,.17,d);
    // Bright sky reflected in the water film until the surface drains.
    float film=smoothstep(-.36,.02,d)*wet*(.4+.6*cos(phase+1.)*.5+.3);
    sand+=vec3(.024,.055,.085)*film*(.52+terrain(q*vec2(51.,8.)));
    float aa=max(px,fwidth(d)*.66);
    sand*=.59+.41*smoothstep(0.,.019,abs(d));
    vec3 c=mix(sand,water,smoothstep(-aa,aa,d));
    float breaker=.5+.5*sin(phase);
    vec2 drift=q-vec2(.03*sin(phase),reach*.33+.21*cos(t-.99));
    vec2 eddy=curlField(5.*drift+.19*vec2(sin(t),cos(t)));
    vec2 foam=drift+.083*eddy+.012*curlField(19.*drift);
    float cloud=terrain(6.*flow)+.39*(terrain(flow*24.)-.5);
    float mass=.28+.26*breaker+.37*exp(-abs(d)/.049)+1.24*(cloud-.5)-.78*abs(d);
    float lobe=pockets(foam*14.);
    float pore=pockets(rot(.87)*drift*54.+eddy*1.6);
    float micro=pockets(drift*132.+.7*eddy);
    float froth=mass+.74*(lobe-.25)+.36*(pore-.25)+.19*(micro-.25)-.435;
    float lip=smoothstep(-aa,aa,d);
    float coverage=smoothstep(-.062-px*13.,.046+px*13.,froth)*lip;
    float edge=smoothstep(-.16,.06,froth)*smoothstep(-.016,0.,d);
    float height=.009*edge+.028*max(0.,mass-.25)*lip;
    vec3 foamN=normalize(vec3(-grad(height),1.));
    float occlusion=smoothstep(-.04,.065,froth);
    vec3 white=vec3(.19,.295,.33)+vec3(.92,.88,.80)*max(dot(foamN,sun),0.);
    white*=.64+.25*occlusion+.39*noise2(drift*317.);
    c*=1.-.41*edge;
    c=mix(c,white,coverage);
    float blur=min(.34,px*84.);
    float rim=(1.-smoothstep(.017,.065+blur,abs(micro-.052)))*.11/(.085+blur);
    float glint=smoothstep(-.8,.48,dot(grad(micro)/132.,-sun.xy));
    float spray=smoothstep(.19,.51,mass)*lip;
    c+=vec3(.40,.51,.51)*(.17+.92*glint)*spray*rim*(1.-coverage);
    float relic=smoothstep(.54,.76,terrain(q*19.))*smoothstep(-.284,-.24,shore)*exp(-sq((shore+.241)/.05))
               *smoothstep(-.23,.2,-sin(phase))*(1.-smoothstep(-.05,0.,d));
    c+=vec3(.41,.44,.39)*relic*(1.-smoothstep(.02,.15,abs(pockets(q*109.))));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

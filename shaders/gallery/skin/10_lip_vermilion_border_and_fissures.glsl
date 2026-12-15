#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-skin-lib-10-lip-vermilion-border-and-fissures
// 3D sculpted human lip/vermilion specimen showing the crisp raised vermilion
// border (Cupid's bow white roll) transitioning sharply from fine-pored
// keratinized perioral skin to thin, hemoglobin-rich vermilion tissue with
// deep vertical moisture-sensitive fissures and glossy saliva film.
// uOpen (0..1): transitions from hydrated glossy lip (0) to dry deeply fissured chapped lip (1).
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Hash without sine (adapted from David Hoskins)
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
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float g(float a){return exp(-a*a);}
float sat(float a){return clamp(a,0.,1.);}
float noiseC(vec2 p){return vnoise(p)-.5;}
// Site distance and gap to second neighbour. Stretch along tissue tension.
vec2 cells(vec2 p){
    vec2 id=floor(p), f=p-id;
    float a=8.,b=8.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=vec2(i,j),r=k+.07+.86*hash22(id+k)-f;
        float d=dot(r,r);
        b=min(b,max(a,d));a=min(a,d);
    }
    return vec2(sqrt(a),sqrt(b)-sqrt(a));
}
struct Form{float h,lip,roll,d,span,upper,corner,t;};
Form anatomy(vec2 p){
    // Distances in nominal millimetres. Both surfaces use the same seal.
    float x=p.x,y=p.y,a=sqrt(x*x+1.6),r=abs(x)/24.;
    float span=max(0.,1.-r*r);
    span*=smoothstep(0.,.19,span);
    float mid=.49*g((a-6.8)/4.3)-.83*g((x-.57)/3.9)-.47*g((a-15.)/5.)+.49*g((a-23.)/3.)+.021*x;
    mid+=.17*noiseC(p*.75)+.33*noiseC(p*.24)+.072*noiseC(1.85*p);
    float dy=y-mid,d=abs(dy),up=smoothstep(-.25,.25,dy);
    float top=(6.87+1.17*g((a-5.4+.07*x)/4.)-.27*g(x/3.5)-.12*g((a-14.)/6.))*span;
    float bottom=(9.62+.44*g((a-7.)/4.)-.53*g(x/3.7)+.033*x)*span*sqrt(sqrt(span));
    float w=mix(bottom,top,up),t=d/sqrt(.65+w*w);
    float e=w-d+.34*noiseC(p*.7)+.12*noiseC(p*2.4);
    float lip=smoothstep(-.82,.53,e)*smoothstep(0.,.16,span);
    float roll=g((y-mid-top-.32)/.81)*span*smoothstep(.2,2.,top);
    float corner=g((a-23.8)/2.5)*g(d/1.9);
    float h=-.009*x*x-.002*y*y+2.3*g(d/10.)*span;
    h+=smoothstep(5.,11.,y)*(.62*g((a-5.2+.13*(y-8.))/2.55)-.53*g(x/3.6));
    h-=.65*g((a-24.7+.29*y)/1.85)*g((y+2.1)/5.1);
    h-=1.83*g((y+12.)/3.6)*g(x/12.)+1.45*corner;
    float body=mix(3.92+.81*g((a-5.5)/5.),3.31+.78*g(x/3.7),up);
    h+=body*span*g((t-mix(.435,.49,up))/mix(.62,.79,up))*(1.-.1*sat(uOpen));
    h+=.29*roll-1.3*g(d/1.19)*smoothstep(0.,.24,span);
    return Form(h,lip,roll,d,span,up,corner,t);
}
vec3 textureRelief(vec2 p,Form f){
    float dry=sat(uOpen);
    vec2 q=p;
    q.x+=.014*p.x*abs(p.y)+.76*sin(p.x*.62+.26*p.y)+.62*noiseC(p*.39)+.14*noiseC(p*1.6);
    q.y+=noiseC(p*.42)+.15*p.x;
    vec2 A=cells(q*vec2(.53,.166)),B=cells(q*vec2(1.69,.49)+13.);
    float folds=(.17+.85*vnoise(p*.49))*g(A.y/.128)+(.14+.39*vnoise(p*.63))*g(B.y/.14);
    folds*=smoothstep(.0,.115,f.t)*(1.-smoothstep(.65,1.1,f.t));
    vec2 skin=cells(p*1.53+.17*noiseC(p*3.));
    float pores=g(skin.x/.139)*(.25+.75*vnoise(p*1.2));
    float fine=noiseC(p*6.)+.47*noiseC(p*12.);
    float h=mix(-.043*pores-.008*g(skin.y/.09)+.021*fine+.013*noiseC(p*2.7),
        -(.102+.11*dry)*folds+.062*noiseC(q*vec2(2.,.65))+.024*fine+.035*noiseC(q*vec2(.78,1.65)),f.lip);
    return vec3(h,folds,pores);
}
vec2 heights(vec2 p){
    Form f=anatomy(p);
    return vec2(f.h,textureRelief(p,f).x);
}
// Narkowicz ACES fitted curve
vec3 film(vec3 c){return clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);}
void main(){
    float phase=6.2831853*fract(uTime/3.);
    float px=(uCamMode==1?25.:63.)/min(uResolution.x,uResolution.y*1.33333);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(2.,.8);
    Form f=anatomy(p);
    vec3 micro=textureRelief(p,f);
    vec2 s=vec2(max(.036,px*.71),0.);
    vec2 dx=(heights(p+s)-heights(p-s))/(2.*s.x);
    vec2 dy=(heights(p+s.yx)-heights(p-s.yx))/(2.*s.x);
    vec2 slope=vec2(dx.x,dy.x),grain=vec2(dx.y,dy.y);
    vec3 N=normalize(vec3(-slope-grain,1.)),V=vec3(0,0,1);
    vec3 L=normalize(vec3(1.18*cos(phase),.91+.4*sin(phase),1.));
    if(uLightMode==2)L=normalize(vec3(-1.,.25+.25*cos(phase),.19+.09*sin(phase)));
    if(uLightMode==3)L=normalize(vec3(.68*cos(phase),1.,-.19+.08*sin(phase)));
    float dry=sat(uOpen),m=f.lip;
    float variation=noiseC(p*.21)+.54*noiseC(p*.72)+.36*noiseC(p*2.3);
    vec3 skin=vec3(.5,.231,.151)*(1.+.21*variation-.24*micro.z)
        *mix(vec3(1.),vec3(.89,.84,.79),smoothstep(.71,1.03,vnoise(p*1.47)+.21*noiseC(p*3.8)+.17*noiseC(p*.27)));
    vec3 lip=mix(vec3(.462,.114,.124),vec3(.342,.069,.074),f.upper);
    lip*=1.+.32*variation-.34*micro.y;
    lip=mix(lip,skin,.32*smoothstep(.49,1.2,f.t)+.19*dry);
    lip.gb*=.76+.35*smoothstep(.1,.94,f.t)+.18*variation;
    vec3 base=mix(skin,lip,m)+f.roll*vec3(.059,.045,.03);
    float seal=smoothstep(0.,.15,f.span);
    float edge=.38+.13*g(p.x/6.)+.26*noiseC(p*.59);
    float occlusion=(1.-.89*g(f.d/edge)*seal)*(1.-.58*g(f.d/1.53)*seal)*(1.-.55*f.corner);
    // Soft horizon test along the projected light ray. Broad red fill
    // approximates lateral transport around the shadow boundary.
    float horizon=-2.;
    vec2 toLight=normalize(L.xy);
    for(int i=0;i<6;i++){
        float dist=.58*exp2(.88*float(i));
        horizon=max(horizon,(anatomy(p+dist*toLight).h-f.h)/dist);
    }
    float vis=smoothstep(-.54,.44,L.z-horizon*length(L.xy));
    vec3 light=vec3(.255,.215,.238)+vec3(.92,.85,.81)*sat(.24+.76*dot(N,L))
               *mix(vec3(.53,.32,.28),vec3(1.),vis);
    vec3 H=normalize(L+V);
    float nh=sat(dot(N,H));
    float wet=m*(1.-.91*dry)*(.17+.83*g(f.d/4.8));
    float shine=.043*pow(nh,22.)+wet*(.235*pow(nh,108.)+.86*pow(nh,352.));
    shine*=.18+.82*vis;
    shine*=smoothstep(.33,1.05,f.d)+(1.-seal)*(1.-smoothstep(.33,1.05,f.d));
    float shelter=g((p.y+10.9)/2.8)*g(p.x/12.);
    vec3 c=(base*light+shine)*occlusion*(1.-.38*shelter);
    c*=vec3(1.,.94,.97)*(.98-.16*smoothstep(11.,22.,abs(p.y)));
    c*=1.-.35*smoothstep(16.,38.,length(p));
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(pow(film(c),vec3(.45455)),1.);
}

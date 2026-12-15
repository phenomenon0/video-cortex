#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-04-rivulet-splitting-around-an-obstacle
// Runoff splitting at a river pebble on a sloping granite slab.
// uResolution: framebuffer dimensions in pixels. Optional uTime: seconds (default 0).
precision highp float;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen;
const float TAU=6.2831853;
float phase,px;
vec3 L;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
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

// Longitudinal coordinate is positive uphill. The broader west bypass takes more discharge.
float axis(float y){return .10*sin(4.*y+.27)-.026-.48*y*bell(y/.51);}
float spread(float y){return exp(-pow(abs((y+.035)/.525),2.43));}
float radius(vec2 p){
    vec2 q=vec2(p.x+.115*p.y,p.y-.08*p.x)/vec2(.325,.382);
    q.x*=1.+.115*q.y;
    return pow(pow(abs(q.x),2.38)+pow(abs(q.y),2.38),1./2.38)
        +.16*(terrain(p*4.+8.)-.5)+.035*(terrain(21.*p)-.5);
}
float banks(vec2 p){
    float y=p.y,x=p.x-axis(y);
    float w=.221+.022*sin(6.*y+1.4)+.016*sin(11.*y-.5);
    return abs(x+.034*spread(y))-w-.355*spread(y)
        +.079*(terrain(p*vec2(5.,3.)+19.)-.5)+.013*(terrain(p*24.)-.5);
}
float path(float y,float lane){
    float edge=axis(y)-.034*spread(y)+sign(lane)*(.221+.022*sin(6.*y+1.4)+.016*sin(11.*y-.5)+.355*spread(y));
    float inside=mix(axis(y),-.115*y,spread(y))+sign(lane)*.346*exp(-pow(abs(y/.405),2.85));
    return mix(inside,edge,abs(lane));
}
// Periodic noise advected downhill in curved stream coordinates
float drift(vec2 p,float count){
    float v=p.y*count,f=fract(v); v=floor(v);
    return mix(noise2(vec2(p.x,mod(v,count))),noise2(vec2(p.x,mod(v+1.,count))),f*f*(3.-2.*f));
}
float surface(vec2 p){
    float y=p.y,d=banks(p),r=(radius(p)-1.)*.34;
    float side=smoothstep(-.12,.12,p.x-axis(y))*2.-1.;
    float x=p.x-mix(path(y,-.55),path(y,.55),.5+.5*side);
    float s=y/3.6+phase+.026*side*x*sin(5.*y)+.021*x*x;
    float a=drift(vec2(9.*x,s),14.);
    float b=drift(vec2(22.*x+2.*a,s+.016*a),31.);
    float wave=(a-.5)*.019+(b-.5)*.007+.002*sin(TAU*11.*s+4.*a+2.*b);
    // Converging surface disturbances below the lee of the stone.
    float wake=bell((y+.58)/.23)*bell((p.x-axis(y))/.17);
    wave+=.006*wake*(drift(vec2(14.*x+2.*b,s+.013*a+.036*sqrt(.001+sq(p.x-axis(y)))),42.)-.5);
    float runup=.023*bell((y-.39)/.16)*bell(p.x/.23);
    return smoothstep(-.012,.104,-d)*(.036+wave+runup+.019*exp(-max(0.,r)/.034))
           +.007*bell((d+.016)/.018);
}
vec3 sky(vec3 v){
    float gap=terrain(v.xy*2.7+12.)+.17*v.z-.41*v.x-.18*v.y;
    return mix(vec3(.056,.088,.069),vec3(1.28,1.98,2.6),smoothstep(.48,.77,gap))
        +vec3(10.,8.,6.)*pow(max(0.,dot(v,L)),76.);
}
float sun(vec2 p){return .16+.84*smoothstep(.29,.62,terrain(p*1.68+2.)+.26*bell(length(p)/.75));}
vec3 slab(vec2 p,float wet,vec2 refr){
    float coarse=terrain(p*3.7);
    vec2 q=p+refr+.105*coarse+.005*terrain(34.*p);
    float feld=terrain(q*35.),grain=noise2(q*139.);
    float mica=smoothstep(.58,.79,feld*.6+grain*.4);
    float seam=abs(q.y+.48*q.x+.33*terrain(q*2.)-.84);
    float crack=1.-smoothstep(.001,.009,seam);
    float h=.022*coarse+.006*feld+.0013*grain-.004*crack;
    vec3 n=normalize(vec3(-dFdx(h),-dFdy(h),px+length(refr)*.5));
    vec3 c=mix(vec3(.076,.062,.058),vec3(.49,.406,.31),coarse);
    c*= (.48+feld*.73+.37*grain)*(1.-.82*mica)*(1.-.78*crack);
    c+=vec3(.38)*smoothstep(.72,.86,grain)*feld;
    c*=.77+.42*smoothstep(.28,.68,feld);
    c*=mix(vec3(1.),vec3(.32,.39,.405),wet);
    float shadow=smoothstep(.8,1.14,radius(p-.235*mat2(.914,-.406,.406,.914)*L.xy));
    return c*(vec3(.19,.25,.33)+vec3(1.22,1.,.73)*max(0.,dot(n,L))*sun(p)*shadow);
}
vec3 stone(vec2 p,float r){
    float z=sqrt(max(.0001,1.-r*r));
    vec2 q=p+vec2(.07,-.13)*z;
    float grit=terrain(q*29.),fine=noise2(q*167.);
    float vein=q.y-.46*q.x+.058*terrain(q*8.)+.008*grit+.036;
    float band=1.-smoothstep(.006,.014,abs(vein)+.018*(grit-.5)+.005*(fine-.5));
    band+=.48*bell((vein-.024+.013*terrain(q*15.))/.003);
    float h=.202*z+.018*terrain(q*7.)+.002*grit+.00036*fine+.0004*band;
    vec3 n=normalize(vec3(-dFdx(h),-dFdy(h),px));
    vec3 c=mix(vec3(.018,.025,.031),vec3(.113,.112,.095),terrain(q*9.));
    c=mix(c,vec3(.53,.44,.34)*(.18+grit+.4*fine),band);
    c*=.36+.71*grit+.56*fine;
    c+=.09*smoothstep(.77,.95,fine)*grit;
    c*=vec3(.2,.29,.43)+vec3(1.25,1.,.75)*max(dot(n,L),0.)*sun(p);
    vec3 v=reflect(vec3(0,0,-1),n);
    return (c+.011*sky(v)+.24*pow(max(0.,dot(v,L)),12.))*(.24+.76*smoothstep(.08,.6,z));
}
vec3 bubbles(vec2 p,vec3 c){
    for(int i=0;i<36;i++){
        float id=float(i),y=3.6*(.5-fract(phase+hash(vec2(id,5.))));
        float lane=(i<22?-1.:1.)*(.36+.26*hash(vec2(id,6.)));
        float rad=.003+.01*sq(hash(vec2(id,7.)));
        vec2 q=(p-vec2(path(y,lane),y))/rad;
        float r=length(q);
        float alpha=1.-smoothstep(.91,1.05+px/rad,r);
        vec3 gas=c*.42+vec3(.55,.7,.77)*(bell((r-.81)/.19)*(.48-.32*q.y)+2.*bell(length(q-vec2(-.29,.38))/.32));
        c=mix(c,gas,alpha*min(1.,rad/px));
    }
    return c;
}
// Filmic curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
void main(){
    phase=fract(uTime/3.);
    L=normalize(uLightMode==2?vec3(-1,.24,.19):uLightMode==3?vec3(.2,1,.46):vec3(-.58,.56,.78));
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    px=2./uResolution.y;
    if(uCamMode==1){uv=uv*.43+vec2(-.395,.21);px*=.43;}
    vec2 p=mat2(.914,-.406,.406,.914)*uv*vec2(1.,1.16);
    float d=banks(p),r=radius(p);
    vec2 e=vec2(.0028,0.);
    vec3 n=normalize(vec3(surface(p-e)-surface(p+e),surface(p-e.yx)-surface(p+e.yx),.0056));
    n.xy=mat2(.914,.406,-.406,.914)*n.xy;
    vec3 v=reflect(normalize(vec3(-.09,.34,-1)),n);
    float wet=1.-smoothstep(-.01,.105,d+.09*(terrain(p*10.)-.5));
    vec3 bed=slab(p,wet,-.052*mat2(.914,-.406,.406,.914)*n.xy*smoothstep(0.,.045,-d));
    float ao=.21+.79*smoothstep(.97,1.32,r);
    float glint=bell((d+.009)/.004)*(.3+.7*terrain(p*13.));
    vec3 water=bed*vec3(.52,.85,.86)*ao+sky(v)*(.049+.6*pow(max(0.,1.-n.z),3.))*ao;
    water+=vec3(.13,.16,.21)*glint;
    water=bubbles(p,water);
    vec3 c=mix(bed,water,1.-smoothstep(-px,px,d));
    c=mix(c,stone(p,r),1.-smoothstep(1.-px*3.,1.+px*3.,r));
    c*=max(.38,1.2-.27*dot(uv,uv));
    c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(sqrt(c),1.);
}

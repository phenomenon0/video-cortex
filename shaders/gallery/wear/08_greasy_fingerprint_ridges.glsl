#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-08-greasy-fingerprint-ridges
// Sebaceous loop print on smoked glass, with broken ridge endings, pores and pressure drag.
// WebGL2 fullscreen pass. Set uResolution to drawing-buffer pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    uvec2 cell=uvec2(ivec2(floor(p)));
    uint h=(cell.x+731u)*15485863u ^ (cell.y+1871u)*32452843u;
    h=(h^(h>>13u))*49979687u;
    h=(h^(h>>16u))*67867967u;
    return float((h^(h>>11u))>>8u)/16777216.;
}

float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}

mat2 rotate(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float fbm(vec2 p) {
    mat2 m=mat2(1.73,1.12,-1.12,1.73);
    vec2 a=m*p+11., b=m*a+7.;
    return .53*noise(p)+.265*noise(a)+.135*noise(b)+.07*noise(m*b);
}

float sq(float x) { return x*x; }

float gauss(float x) { return exp(-sq(x)); }

uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen;
const float TAU=6.28318530718;
float defect(vec2 q,vec2 a,vec2 b){
    vec2 x=q-a,y=q-b;
    return atan(x.y*y.x-x.x*y.y,dot(x,y)+1e-7);
}
// Millimetres on the glass. Recurve around the end of a bent ridge,
// with pressure distortion on the outer turns.
float deposit(vec2 p,float seed,float px){
    vec2 q=p+seed*35.;
    float grain=noise(q*20.), fine=noise(q*47.);
    float pool=fbm(q*1.25);
    float edge=length(vec2(p.x*(1.+.017*p.y),p.y*.79));
    float pressure=1.-smoothstep(4.6,7.85-seed*1.35,edge+1.7*(pool-.5)+.5*(grain-.5));
    vec2 v=p-vec2(-1.+seed,1.25);
    v+=vec2(.45*sin(.62*p.y+.23*p.x+seed),.3*cos(.57*p.x+seed));
    v=rotate(.91+.38*seed)*v;
    v.y-=.038*sq(max(v.x,0.));
    // Taper the core progressively and let the outer flow turn under the pad.
    float t=max(v.x,0.);
    float r=length(vec2(min(v.x,0.)+.105*t,v.y));
    float field=r+.026*t*t+.24*sin(p.y*.65+.3*p.x);
    float phase=TAU*(field/.475+.49*(fbm(q*.7)-.5)+.16*(fbm(q*3.)-.5));
    phase+=defect(p,vec2(-3.,2.),vec2(-4.,3.3));
    phase+=defect(p,vec2(-.8,4.5),vec2(1.,4.2));
    phase+=defect(p,vec2(2.1,.8),vec2(3.8,-1.));
    phase+=defect(p,vec2(-2.5,-2.8),vec2(-.3,-4.1));
    phase+=defect(p,vec2(.4,-.9),vec2(1.2,-1.8));
    float slip=smoothstep(-2.,6.,p.x-p.y+.6*pool);
    float moisture=.61*pool+.27*noise(q*4.5)+.12*grain;
    float width=.24*(pressure-1.)+1.65*(moisture-.48)+.24*(fine-.5);
    float aa=.26+min(1.25,px*9.);
    float ridge=smoothstep(-aa,aa,cos(phase)+width);
    // Short trails of partial transfer where the pad slid on release.
    float trace=noise(q*vec2(17.,2.7));
    float sweep=2.25*slip*(.62+.74*pool);
    float smear=.5+.41*cos(phase-sweep)*sin(sweep+.001)/(sweep+.001);
    // Constrain sweat openings to the crest and break up dry margins separately.
    float crest=cos(phase+.44*(grain-.5));
    float pores=smoothstep(.66,.86,noise(rotate(.6)*q*6.3)+.17*(crest-1.));
    float dry=smoothstep(.71,.91,noise(q*5.7)+.12*(grain-.5));
    float fissure=p.y+.61*p.x+.13*sin(2.*p.x)+.09*pool;
    float crease=gauss((fissure-2.9)/.062)*gauss((p.x+1.)/2.);
    float beading=noise(q*93.);
    float oil=mix(ridge,smear,.55*slip*(.32+trace))*smoothstep(.2,.72,moisture+.09*(fine-.5));
    oil*= (1.-.94*pores)*(1.-.71*dry)*(1.-.92*crease);
    return pressure*(oil*(.49+.32*grain+.23*fine+.2*beading)+.034*trace*trace*slip+.022*pool);
}
// Filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
vec3 film(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    float px=(uCamMode==1?8.:20.)/max(1.,min(uResolution.x,uResolution.y));
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(-2.6,1.);
    float a=TAU*fract(uTime/3.)-.94248;
    float oil=deposit(rotate(-.26)*(p+vec2(2.,0.)),0.,px);
    oil+=.39*deposit(rotate(.38)*(p-vec2(11.65,7.7)),1.,px);
    vec2 uv=rotate(.48+.17*cos(a))*p;
    float x=uv.x-6.7*cos(a)+1.7;
    float key=gauss(x/5.6)*gauss((uv.y-3.*sin(a))/12.);
    float strip=gauss((x-4.9)/.79)*gauss((uv.y+3.)/7.);
    float fill=gauss((uv.x+7.)/5.);
    vec3 cool=vec3(.36,.66,1.), warm=vec3(1.,.74,.43);
    vec3 glass=vec3(.003,.006,.011)+cool*(.017*fill+.017*key+.105*strip);
    float dust=smoothstep(.914,.999,noise(rotate(.74)*p*12.+57.));
    glass+=dust*(.005+.016*key);
    // The oily film broadens the reflected light and partially masks its sharp image.
    vec3 scatter=cool*(.026+.112*fill+.1*gauss((x-5.)/2.5))+warm*.54*key;
    vec2 slope=vec2(dFdx(oil),dFdy(oil))/px;
    float glint=gauss((x-.095*dot(slope,vec2(.8,-.6)))/1.8);
    // Weak wavelength-dependent return through uneven residue.
    vec3 tint=cos(vec3(6.4,7.6,9.1)*(.6*oil+.83*noise(p*1.9)+.27));
    scatter*=1.+.082*tint;
    scatter+=warm*glint*.28*smoothstep(3.,29.,length(slope));
    if(uLightMode==2)scatter*=.25+2.1*gauss(x/2.6);
    if(uLightMode==3){glass+=vec3(.55,.69,.78)*(.2+.6*key);scatter*=.12;}
    vec3 col=film(mix(glass,scatter,clamp(oil,0.,1.)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}

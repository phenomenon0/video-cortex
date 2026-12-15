#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-15-charring-front
// A split billet on a hearth: fissured charcoal, a narrow pyrolysis zone and exposed oak.
// uResolution in framebuffer pixels. Optional uTime in seconds; zero shows an intermediate stage.
precision highp float;
precision highp int;
uniform int uLightMode, uCamMode;
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash(vec2 v) {
    vec3 p=fract(v.xyx*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}

vec2 hash2(vec2 p) {
    return vec2(hash(p),hash(p+vec2(52.4,17.8)));
}

float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 octave=mat2(1.73,1.12,-1.12,1.73);
    float value=0.0, weight=.53;
    for(int i=0;i<4;i++){
        value+=weight*noise2(p); p=octave*p+vec2(9.4,17.1); weight*=.50;
    }
    return value;
}

float gauss(float v) { return exp(-v*v); }

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float pixel() { return (uCamMode==1?.82:2.0)/min(uResolution.x,uResolution.y); }

vec2 screen() { return (gl_FragCoord.xy-.5*uResolution)*pixel(); }

float inside(float d) { return 1.0-smoothstep(-.65*pixel(),.65*pixel(),d); }

vec3 charCells(vec2 p) {
    vec2 k=floor(p);
    float first=9.0,second=9.0,seed=0.0;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        vec2 id=k+vec2(x,y), v=id+.16+.68*hash2(id)-p;
        float d=dot(v,v);
        if(d<first){second=first;first=d;seed=hash(id+3.9);}else second=min(second,d);
    }
    return vec3(sqrt(second)-sqrt(first),sqrt(first),seed);
}
float sat(float x){return clamp(x,0.,1.);}
vec3 develop(vec3 c){
    c=max(c,vec3(.002));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    c=pow(min(c,vec3(1)),vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return c;
}
struct Sample {
    float height,face,base,top,mask,carbon,dust,grit,wood,seed,open,f,ash,vein;
    vec3 oak;
};
Sample billet(vec2 q){
    float x=q.x,y=q.y;
    float worn=1.-smoothstep(-.72,.03,x);
    float flake=fbm(vec2(23.*x,6.));
    float edge=-.365+.082*worn+.054*(fbm(vec2(x*4.,.8))-.5)+(.027+.067*worn)*(flake-.5);
    float top=.565-.095*worn+.16*(fbm(vec2(x*4.,7.))-.5)+(.028+.063*worn)*(fbm(vec2(x*26.,3.))-.5);
    float base=edge-.241+.038*(fbm(vec2(x*14.,2.))-.5);
    float face=smoothstep(-.009,.012,y-edge);
    float mask=inside(y-top)*inside(base-y);
    // Deflect the split fibres around the embedded branch.
    vec2 k=rot(.09)*(q-vec2(.74,.164))*vec2(5.65,11.);
    k.y+=.16*k.x*k.x/(1.+dot(k,k));
    float r=length(k)+.36*(fbm(k*2.)-.5)+.08*(fbm(k*8.)-.5);
    float g=y+.042*sin(3.2*x+2.*y)+.073*(fbm(q*vec2(1.9,5.))-.5);
    g-=.084*k.y*exp(-.65*r*r);
    g=mix(y-.15*(edge+.4),g,face);
    vec2 uv=vec2(x,g);
    float wood=fbm(uv*vec2(4,65));
    float ring=14.*g+1.75*noise2(vec2(5.*g,1.3))+.23*wood;
    float late=gauss((fract(ring)-.5)*6.);
    float fibre=fbm(uv*vec2(17,283));
    float pore=smoothstep(.56,.83,fibre+.09*late);
    float burl=1.-smoothstep(.77,1.13,r);
    float scar=gauss((k.y+.084*sin(5.*k.x)+.14*(wood-.5))/(.013+.072*gauss(k.x*2.1)))*gauss(k.x*.85);
    float tint=.25+.75*wood+.35*fibre-.19*late-.35*pore;
    tint=mix(tint,.08+.37*r+.25*noise2(vec2(r*12.,k.y))+.17*fibre,burl);
    tint*=1.-.54*gauss((r-.84)*11.);
    tint*=1.-.87*scar;
    vec3 oak=vec3(.49,.229,.084)*tint*tint;
    float grit=fbm(q*145.);
    float ash=fbm(q*vec2(5.2,8.4));
    float vein=fbm(q*vec2(3.,44.));
    float f=x+.29*y+.32*(ash-.5)+.33*(vein-.5)+.16*sin(6.*y)+.065*(grit-.5);
    float carbon=1.-smoothstep(-.045,.026,f);
    oak*=mix(vec3(.064,.022,.014),vec3(1),smoothstep(-.04,.38,f));
    // Shrinkage breaks the shell in two scales.
    vec2 a=vec2(x,y+.034*sin(4.*x)+.024*(vein-.5));
    vec3 cell=charCells(a*vec2(4.35,8.1)+vec2(ash*1.21+.24*grit,.15*wood+.49*fbm(q*11.)));
    vec3 sub=charCells(a*vec2(8.,23.)+.39*vec2(vein,ash)+.083*vec2(grit,wood));
    float gap=cell.x;
    float split=exp(-gap*(12.+8.*wood));
    float check=exp(-sub.x*12.)*smoothstep(.26,.66,vein);
    float open=sat(1.49*split+.87*check);
    float dust=smoothstep(.43,.72,ash+.23*(cell.z-.5)+.22*(grit-.5))*smoothstep(.02,.58,-f);
    float h=.022*smoothstep(.0,.32,gap)+.009*cell.z+.003*grit+.006*vein-.007*check+.001*fibre;
    h=mix(.008*wood+.0014*fibre-.0011*pore-.001*late-.008*scar,h,carbon);
    return Sample(h,face,base,top,mask,carbon,dust,grit,wood,cell.z,open,f,ash,vein,oak);
}
vec3 render(vec2 offset){
    vec2 p=screen()+offset*pixel(), q=rot(-.243)*p;
    if(uCamMode==1) q+=vec2(-.08,-.12);
    float t=6.2831853*fract(uTime/3.);
    vec3 L=normalize(uLightMode==2?vec3(-1,.22,.19):uLightMode==3?vec3(.2,1,.33):vec3(-.42,.75,.77));
    Sample m=billet(q);
    float x=q.x,y=q.y,face=m.face,base=m.base,top=m.top,mask=m.mask,carbon=m.carbon;
    float dust=m.dust,grit=m.grit,wood=m.wood,open=m.open,f=m.f,ash=m.ash,vein=m.vein;
    vec3 oak=m.oak;
    float e=max(.0016,pixel()*.94);
    vec2 grad=vec2(billet(q+vec2(e,0)).height,billet(q+vec2(0,e)).height)-m.height;
    vec3 n=normalize(vec3(-grad,e));
    n.yz=rot(1.24*(1.-face))*n.yz;
    float light=max(0.,dot(n,L));
    float gloss=pow(max(dot(n,normalize(L+vec3(0,0,1))),0.),18.);
    vec3 coal=mix(vec3(.024,.026,.031)*(.54+m.seed),vec3(.19,.18,.16),dust);
    coal*=.5+.95*grit+.24*wood;
    vec3 c=mix(oak,coal,carbon)*(vec3(.25,.29,.36)+light*1.04);
    c+=vec3(.73,.83,1)*gloss*mix(.026,.061,carbon)*(.25+grit);
    c*=(.46+.54*face)*(1.-.92*carbon*open);
    // A draft reaches successive pockets along the front.
    float wave=.5+.5*cos(t-5.7*y+3.*ash-4.4*x-3.6);
    float heat=exp(-abs(f+.16)*4.6)*(.093+1.24*wave*wave)*(.12+1.35*vein)*(.34+1.23*grit);
    float hot=heat*carbon*(open*open+.06*open+.01);
    float emit=uLightMode==1?0.:1.;
    c+=emit*(vec3(3.18,.295,.01)*hot+vec3(.9,.55,.09)*hot*hot+
        vec3(.11,.011,.002)*heat*(.36+open));
    float d=max(base-y,y-top);
    float stone=fbm(p*6.)+.44*fbm(p*63.)+.24*(fbm(p*172.)-.5);
    vec3 hearth=vec3(.038,.045,.054)*stone*stone*(.09+.91*smoothstep(.0,.31,d));
    hearth+=emit*vec3(.064,.008,.001)*exp(-max(0.,d)*8.-abs(x+.18)*4.)*(.61+.39*cos(t-5.7*clamp(y,base,top)-1.4));
    c=mix(hearth,c,mask);
    c*=1.-.45*smoothstep(.46,1.74,length(p));
    return develop(c);
}
void main(){
    vec2 jitter=vec2(.17,.27);
    fragColor=vec4(.5*(render(-jitter)+render(jitter)),1.);
}

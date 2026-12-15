#version 300 es
// Ridged butterfly wing scales
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-04-ridged-butterfly-wing-scales
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode; // 0 studio, 1 neutral, 2 grazing, 3 backlit
uniform int uCamMode;   // 1 macro
out vec4 fragColor;
const float PI=3.14159265359, TAU=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}
float gauss(float x){return exp(-x*x);}
mat2 spin(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float rand(vec2 cell){
    uvec2 k=uvec2(ivec2(cell)); uint h=k.x*1597334677u+k.y*3812015801u+1136930381u;
    h=(h^(h>>16u))*2246822519u;return float(h^(h>>13u))/4294967295.;
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(rand(i),rand(i+vec2(1,0)),f.x),mix(rand(i+vec2(0,1)),rand(i+1.),f.x),f.y);
}
struct Blade {vec2 id;float x,y,k,d,h;};
Blade leaf(vec2 p,vec2 id){
    float k=rand(id), b=rand(id+32.);
    float y=p.y-id.y*.83-.32*(b-.5);
    float left=.18*(rand(id-12.)-.5);
    float right=.18*(rand(id-vec2(11,12))-.5);
    float x=(p.x+.041*sin((p.y-id.y*.83)*2.1+id.y*2.4)-id.x-.5*mod(id.y,2.)-.5*(left+right))/(1.+right-left);

    float w=.48-.045*(y-.42)*(y-.42)-.25*smoothstep(1.2,1.94,y);
    float tooth=x*(4.8+2.9*k)+b;
    float notch=1.-abs(fract(tooth)-.5)*2.;
    float wear=noise2(vec2(x*92.,k*81.));
    float tip=.89*x*x+(.064+.10*rand(id+21.))*notch*notch+.022*wear+.045*smoothstep(.84,1.,wear)+.026*sin(43.*x+k*9.)+.09*x*(k-.5);
    float d=max(abs(x)-w,max(tip-y,y-1.95));
    float h=(1.95-y)*(.17+.014*(k-.5))+.036*(1.-4.*x*x)*sat(1.95-y);
    return Blade(id,x,y,k,d,h);
}
float offset(float r){return .17*(rand(vec2(r,41))-.5);}
Blade rowAt(vec2 p,float r){
    p.x-=offset(r);
    float c=floor(p.x-.5*mod(r,2.)+.5);
    Blade a=leaf(p,vec2(c,r));
    if(a.d>-.04){
        Blade b=leaf(p,vec2(c+sign(a.x),r));
        if(b.d<a.d)a=b;
    }
    return a;
}
vec3 shade(vec2 p,float ph,float px){
    p.x+=.23*sin(.91*p.y+.35*p.x);
    p.y+=.25*sin(.96*p.x)+.07*sin(2.4*p.x+.6*p.y);
    float r=floor((p.y+.23)/.83);
    Blade a=rowAt(p,r);
    for(int i=1;i<=3;i++)if(a.d>0.)a=rowAt(p,r-float(i));
    float x=a.x,y=a.y,k=a.k;
    vec3 light=normalize(vec3(.69*sin(ph+.32),-.46+.32*cos(ph),.85));
    if(uLightMode==2)light=normalize(vec3(-.85,.14+.27*cos(ph),.34+.12*sin(ph)));
    if(uLightMode==3)light=normalize(vec3(.33*sin(ph),1.,.42));
    float shade=1.;
    for(int i=1;i<=2;i++){
        // Project a continuous mean canopy height to avoid jumping between casters.
        float z=max(.035,(1.95-p.y+.83*(a.id.y+float(i)))*.17+.023-a.h);
        float row=a.id.y+float(i);
        float edge=rowAt(p,row).d;
        float projected=rowAt(p+z*light.xy/light.z,row).d;
        shade*=mix(.33,1.,smoothstep(-.06,.12,projected))*(1.-.75*exp(-max(edge,0.)*9.));
    }
    float roll=.26*sin(.94*p.x+.52*p.y)+.43*x+.32*(k-.5)+.063*sin(12.*x+3.*y+8.*k);
    float tilt=.11+.18*gauss(a.d/.026)+.12*cos(p.y)+.12*(rand(a.id+18.)-.5);
    vec3 N=normalize(vec3(roll,tilt,1.));
    vec3 H=normalize(light+vec3(0.,-.44,.9));
    float mismatch=H.x-N.x;
    float flash=gauss(mismatch*4.6)*gauss((H.y-N.y+.43)*2.);
    // Ridge bundles fan out toward the tips. Each channel has its own crossrib spacing.
    float ridge=(x*(31.+8.*k))*(1.+.079*y)+.29*sin(7.*x+y*4.+k*5.);
    ridge+=.19*noise2(vec2(x*18.,y*3.)+a.id);
    float channel=floor(ridge+.5);
    float f=fract(ridge)-.5;
    vec2 pore=vec2(channel+79.*k,y*35.);
    float rib=noise2(pore);
    float crossbar=y*(47.+24.*rand(vec2(channel,k*100.)))+.65*rib+(fract(ridge+.5)-.5)*(rib-.5);
    float bridge=gauss((fract(crossbar)-.5)*7.)*(.32+.68*rib);
    float resolve=1.-smoothstep(.22,.57,px*36.);
    float crest=gauss(f*6.5);
    float wall=gauss((f+.135)*12.);
    float stria=noise2(vec2(floor(ridge)+83.*k,y*6.));
    float textureLight=mix(.77,.405+.55*crest+.385*bridge*(1.-crest)+.24*wall+.12*rib,resolve);
    textureLight*=.68+.58*stria;
    float hue=sat(.57+1.13*mismatch+.43*(k-.5)+.12*(stria-.5));
    vec3 blue=mix(vec3(.145,.09,.36),vec3(.035,.42,.85),smoothstep(.0,.63,hue));
    blue=mix(blue,vec3(.08,.81,.80),smoothstep(.57,1.,hue));
    vec3 col=blue*(.25+1.09*flash)+vec3(.038,.029,.055);
    float melanin=smoothstep(.84,.98,rand(a.id-18.));
    col=mix(col,vec3(.29,.18,.107)*(.61+.68*flash),melanin);
    col*=textureLight*(.73+.39*max(0.,dot(N,light)));
    float rim=gauss(a.d/.009);
    float glint=gauss((mismatch+.08*(stria-.5))*10.)*flash;
    col+=mix(vec3(.45,.77,1.),vec3(1.,.74,.45),melanin)*
        (.24*rim*(.4+stria)+(.07+.37*glint)*resolve*(wall+.37*crest)+.15*glint);
    if(uLightMode==2)col+=vec3(.18,.29,.43)*textureLight*(.4+1.8*wall*resolve+rim);
    if(uLightMode==3)col+=mix(vec3(.13,.35,.41),vec3(.54,.28,.10),melanin)
                          *textureLight*(.44+1.6*exp(-abs(a.d)*11.));
    if(a.d>0.)return vec3(.048,.039,.049);
    return col*(.09+.91*shade)+vec3(.018,.023,.036);
}
void main(){
    float ph=TAU*fract(uTime/3.);
    float px=(uCamMode==1?1.8:4.5)/uResolution.y;
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 delta=vec2(float(i%2)-.5,float(i/2)-.5)*.5;
        vec2 p=spin(-.61)*(gl_FragCoord.xy+delta-.5*uResolution)*px;
        p.y*=1.31;
        c+=.25*shade(p,ph,px);
    }
    c=min(c,vec3(.74))+.25*(1.-exp(-max(c-.74,vec3(0.))*4.));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float sq(float x){return x*x;}
float g(float x){return exp2(-x*x);}
float bell(vec2 x){return exp2(-dot(x,x));}
float hash(vec2 p){
    vec3 a=fract(p.xyx*vec3(.1031,.1030,.0973));
    a+=dot(a,a.yzx+33.33);
    return fract((a.x+a.y)*a.z);
}
float noise(vec2 p){
    vec2 i=floor(p),a=fract(p);
    a=a*a*(3.-2.*a);
    return mix(mix(hash(i),hash(i+vec2(1,0)),a.x),mix(hash(i+vec2(0,1)),hash(i+1.),a.x),a.y)-.5;
}
// #983   A cushion after someone stands up
// Closed form response of independently damped modes.
float age,reload;
float memory(float k){
    float x=age*k;
    return mix((1.+x)*exp(-x),1.,reload);
}
float pressure(vec2 p){
    vec2 q=p-vec2(.025,.14);
    float a=bell((q+vec2(.285,.045))*vec2(3.26,2.44));
    float b=bell((q-vec2(.277,.027))*vec2(3.6,2.72));
    float c=bell(vec2((abs(p.x+.058)-.33+.09*p.y)*5.3,(p.y+.38)*2.9));
    return .37*(a*memory(1.23)+b*memory(1.91))+.151*c*memory(2.54);
}
float rim(vec2 p){
    vec2 a=abs(p);
    vec2 b=a-vec2(1.27-.05*a.y*a.y,1.012-.063*a.x*a.x);
    float k=max(.0,.44-abs(b.x-b.y));
    return -max(b.x,b.y)-k*k*(.25/.44);
}
float pleat(vec2 p,vec2 center, vec2 dir,float bend, float w){
    vec2 d=p-center;
    float x=dot(d,dir);
    float y=dot(d,vec2(-dir.y,dir.x))+bend*x*x;
    float z=y/(w*(1.+x*x*16.));
    return g(x*5.7)*(.38*g(.74*z-1.38)-g(z));
}
float folds(vec2 p){
    float f=0.;
    if(p.x<0.){
        f+=.022*pleat(p,vec2(-.64,.42),vec2(.87,-.49),.42,.026);
        f+=.010*pleat(p,vec2(-.78,.394),vec2(.94,-.34),-.38,.013);
        f+=.014*pleat(p,vec2(-.66,.03),vec2(.97,.25),.74,.019);
        f+=.026*pleat(p,vec2(-.69,-.29),vec2(.88,.48),-.59,.035);
        f+=.009*pleat(p,vec2(-.77,-.405),vec2(.76,.65),-.65,.015);
        f+=.012*pleat(p,vec2(-.33,.65),vec2(.38,-.92),-.52,.021);
    }else{
        f+=.025*pleat(p,vec2(.56,.515),vec2(.66,.75),.62,.024);
        f+=.011*pleat(p,vec2(.67,.53),vec2(.82,.57),-.39,.016);
        f+=.018*pleat(p,vec2(.73,.27),vec2(.99,.12),-.65,.034);
        f+=.027*pleat(p,vec2(.65,-.12),vec2(.94,-.34),.55,.028);
        f+=.011*pleat(p,vec2(.69,-.214),vec2(.87,-.49),.23,.016);
        f+=.015*pleat(p,vec2(.48,-.61),vec2(.36,-.93),-.43,.041);
    }
    return f*memory(1.89+.62*p.x);
}
float height(vec2 p){
    float edge=rim(p);
    float crown=.143*(1.-dot(p*p,vec2(.43,.63)))-.149*exp2(-max(edge,0.)*11.);
    return crown-pressure(p)+folds(p)*smoothstep(.0,.16,edge)
        +.018*noise(p*4.1)+.006*noise(p*10.);
}
vec3 film(vec3 x){
    return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 s=uCamMode==1?uv*.735+vec2(-.5,.06):uv*1.83;
    float t=3.*fract(uTime/3.);
    age=max(t-.42,0.);

    reload=mix(smoothstep(2.36,2.99,t),1.,uOpen);
    vec2 p=vec2(s.x-.315*s.y,(s.y+.167*s.x-.039)*1.46)/(1.-.161*s.y);
    p.y+=.018*sin(p.x*3.2)+.025*p.x*p.x;
    float dip=memory(2.1)*g(p.x*1.72)*smoothstep(.23,.93,-p.y);
    p.y+=.066*dip;
    float edge=rim(p)+.006*noise(p*17.);
    vec2 inward=normalize(vec2(dFdx(edge),dFdy(edge))+vec2(1e-8));
    float seam=edge+.011;
    bool top=edge>0.;
    vec2 q=p;
    q.y+=.54*pressure(p);
    q.y=mix(q.y,p.y+.54*pressure(q),.63);
    float depth=pressure(q);
    float H=height(q);
    // Transform screen derivatives back into cloth coordinates.
    vec2 dx=dFdx(q),dy=dFdy(q);
    vec2 grad=(dFdx(H)*vec2(dy.y,-dy.x)+dFdy(H)*vec2(-dx.y,dx.x))/max(dx.x*dy.y-dx.y*dy.x,1.e-9);
    vec3 N=normalize(vec3(-grad,1.));
    float ao=exp2(-4.55*depth);
    float loose=noise(q*7.)+.48*noise(q*19.)+.21*noise(q*46.);
    if(!top){
        float a=abs(p.y)-1.;
        if(p.y>0.){
            float x=p.x+.13*p.y;
            N=normalize(vec3(.32*sin(x*10.),-.86,.5));
            ao=.48*smoothstep(-.02,.31,-edge)*(.85-.76*g(35.*(x-.76)));
        }else{
            N=normalize(vec3(.12*sin(22.*p.x+a*4.),-1.,.19-.83*a));
            ao=(.77-.54*smoothstep(.10,.43,a))*(1.-.97*smoothstep(1.02,1.31,abs(p.x)+.1*a));
        }
    }
    ao*=1.-.76*g(seam*29.);
    if(abs(seam)<.017){
        float x=seam/.017;
        vec2 side=normalize(mat2(.96,.28,-.28,.96)*inward);
        N=vec3(side*(x*.79-.613*sqrt(1.-x*x)),x*.613+.79*sqrt(1.-x*x));
        ao=(.83-.54*x*x)*(.63+.37*smoothstep(.0,.26,1.02-p.y));
    }
    // Flecked yarn and pile. Filter the interlacing at the pixel footprint.
    vec2 cloth=q+vec2(.008*loose,.004*loose)+vec2(.013,-.061)*depth;
    vec2 tex=cloth*vec2(175.,183.);
    float nap=noise(tex*vec2(.59,1.55))+.65*noise(tex*vec2(2.13,.71));
    float fleck=hash(floor(tex*7.))-.5;
    vec2 yarn=tex+.16*nap;
    vec2 fw=fwidth(tex);
    vec2 weave=cos(yarn*6.2831853)*(1.-smoothstep(vec2(.18),vec2(.74),fw));
    float crossOver=cos(3.14159*(yarn.x+yarn.y));
    float fibre=dot(weave,vec2(.063+.05*crossOver,.066-.05*crossOver));
    float slub=noise(tex*vec2(.18,.85));
    float thread=abs(fract((p.x+.13*p.y)*32.)-.5);
    float stitch=smoothstep(.07,.19,thread)*g((seam-.026)*390.)*smoothstep(.6,.92,inward.y);
    float mottle=.34*loose+.43*nap+.22*fleck+fibre+.18*slub;
    vec3 dye=vec3(.398,.068,.027)*max(.12,1.+mottle);
    dye+=vec3(.29,.098,.032)*stitch;
    if(top)ao*=.51+.49*smoothstep(.0,.19,1.02-p.y);
    vec3 L=normalize(vec3(-.92,.54,.49));
    if(uLightMode==2)L=normalize(vec3(.95,.31,.14));
    if(uLightMode==3)L=normalize(vec3(.23,1.,.32));
    float window=smoothstep(-.68,.04,q.y-.52*q.x+.17*H)*(1.-.82*smoothstep(.59,1.14,q.y-.52*q.x));
    float beam=q.y-.69*q.x+.24*H;
    window*=.44+.56*smoothstep(-.28,-.06,beam);
    window*=1.-.36*g((beam-.88)*9.);
    float sun=uLightMode==0?.19+2.37*window:1.43;
    float nl=dot(N,L)+.066*loose+.05;
    float diffuse=.5*(nl+sqrt(nl*nl+.021));
    vec3 V=normalize(vec3(.19,-.89,.88));
    float velvet=sq(1.-max(0.,dot(N,V)));
    vec3 color=dye*(vec3(.34,.42,.69)*(.57+.43*N.z)+sun*diffuse*vec3(1.5,1.23,.91))
        +vec3(.78,.46,.28)*velvet*(.18+sun*diffuse)*(1.+nap*.5+fleck*.22+fibre);
    color*=ao*(1.05-.26*dot(s,s));
    color=film(max(color,vec3(.003)));
    if(uLightMode==1)color=vec3(dot(color,vec3(.299,.587,.114)));
    fragColor=vec4(color,1.);
}

#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-08-winged-samara-seed
// Amur maple pair in transmitted sunlight. Filmic curve by Krzysztof Narkowicz.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uLightMode;
uniform int uCamMode;
uniform float uOpen;
uniform vec2 uResolution;
out vec4 fragColor;


float sat(float x){ return clamp(x,0.0,1.0); }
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
mat2 turn(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float sq(float x){return x*x;}
float aa;
float mask(float d){return 1.-smoothstep(-aa,aa,d);}
vec3 grove(vec2 p){
    float m=fbm(p*1.9+3.)+.22*p.y-.13*p.x;
    vec3 c=mix(vec3(.004,.014,.018),vec3(.093,.149,.056),smoothstep(.21,1.1,m));
    for(int i=0;i<38;i++){
        float k=float(i);
        vec2 pos=vec2(hash(vec2(k,5)),hash(vec2(k,61)))*vec2(3.4,2.6)-vec2(1.7,1.3);
        float r=.037+.19*hash(vec2(87,k));
        float d=length(p-pos)/r;
        c+=vec3(.55,.63,.32)*(.034+.55*sq(hash(vec2(k,24))))*sq(sat(m))*(1.-smoothstep(.71,1.28,d));
    }
    return c;
}
// Reticulate tissue between bundles.
float lace(vec2 uv){
    vec2 f=fract(uv),a=floor(uv);
    float d=5.,e=5.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 b=vec2(i,j);
        vec2 v=b+.14+.72*vec2(hash(a+b),hash(a+b+31.))-f;
        float h=dot(v,v);
        e=min(e,max(d,h)); d=min(h,d);
    }
    return exp(-12.*(sqrt(e)-sqrt(d)));
}
vec3 fruit(vec3 c,vec2 p,float side,float phase,vec3 sun){
    p.x*=side;
    float id=side*7.;
    float tilt=.72+.044*side+.026*sin(phase*2.+side);
    vec2 q;
    // Local axes along the wing and toward its free margin.
    q=vec2(dot(p,vec2(sin(tilt),-cos(tilt))),dot(p,vec2(-cos(tilt),-sin(tilt))));
    float span=1.425+.058*side;
    float t=clamp(q.x/span,0.,1.);
    float twist=.23*side+.42*sin(phase-.6)+.36*t*side;
    float x=q.x;
    float spar=-.14*sin(3.35*t)-.015*sin(t*8.+id)+.085*t*t;
    float y=(q.y-spar)/cos(twist);
    vec2 tissue=vec2(x,y+spar);
    float edge=fbm(tissue*vec2(15,25)+id)-.5;
    float w=(.41+.016*side)*(.32+.68*smoothstep(.08,.66,t))*sqrt(max(.0,1.-pow(t,5.)));
    float tip=.126*(1.-sqrt(max(.0,1.-sq(max(0.,(t-.84)/.16)))));
    w+=tip;
    float lead=y-tip;
    float d=max(max(-lead+.012*edge,y-w+.027*edge),max(.183-x,x-span));
    float g=fbm(tissue*228.+id);
    float u=sat(y/max(w+.055*t,.001));
    float fiber=y+.009*(fbm(tissue*33.)-.5);
    float vein=0., fold=0.;
    for(int i=0;i<13;i++){
        float k=float(i),r=hash(vec2(k,id));
        float root=.17+.087*(k+.73*r);
        float s=max(0.,x-root);
        float path=s*(.10+.68*sq(1.-root/1.6))+.45*s*s;
        path+=.018*sin(15.*s+id+k)*s;
        float h=fiber-path;
        float radius=.002+.005*sat(1.-2.*s);
        float line=exp(-sq(h/(radius+aa*.46)));
        float branch=abs(h+(.21+.32*r)*max(s-.04-.17*r,0.));
        vein=max(vein,(line+.38*exp(-sq(branch/(.0017+aa*.4))))*smoothstep(0.,.02,s));
        fold+=h*70.*exp(-sq(h/.014))*sat(s*12.);
    }
    float cells=lace(vec2(x*27.,fiber*48.-x*14.)+.45*edge+id);
    float mott=fbm(tissue*8.+id);
    float blush=sat(.85-.92*u+.44*t+.67*(mott-.5)+.26*(g-.5)+.16*edge);
    float freckles=smoothstep(.714,.91,fbm(tissue*109.+id)+.26*(mott-.5));
    float filaments=fbm(vec2(x*38.,(fiber-.36*x)*335.)+id);
    vec3 dye=mix(vec3(1.16,.50,.073),vec3(.47,.015,.026),blush);
    float l=cos(twist+.78*(u-.5)+.25*fold+.28*sin(8.*t+id));
    float transmission=uLightMode==3?1.48:uLightMode==2?.55:1.;
    vec3 wing=dye*(.33+.66*l+.22*fold+.44*(g-.5)+.56*(filaments-.5))*(1.-.55*vein-.30*cells)*(1.-.53*freckles)*transmission;
    wing*=1.-.45*exp(-abs(d)*160.);
    float rib=exp(-sq(lead/(.006+.037*(1.-t))));
    wing=mix(wing,mix(vec3(.21,.099,.008),vec3(.24,.014,.006),smoothstep(.19,.54,t))*(.4+g+filaments)+vec3(.21,.10,.024)*exp(-sq((lead-.008)/.005)),rib);
    wing*=1.-.81*exp(-sq((x-.20)/.164));
    wing+=vec3(.22,.119,.025)*exp(-abs(d)*305.);
    c=mix(c,wing,(1.-smoothstep(-max(aa,.48*fwidth(d)),max(aa,.48*fwidth(d)),d)));
    // The inner faces meet at the common suture. The shell narrows into
    // the vascular bundle that runs along the leading edge.
    float ax=(x-.146)/.192;
    float mid=-.007-.112*smoothstep(.16,.392,x);
    float width=.103*(1.-.28*ax);
    vec2 e=vec2(ax,(q.y-mid)/max(.045,width));
    vec2 uv=vec2(e.x,e.y-.22*e.x*e.x)+id;
    float grooves=fbm(uv*vec2(2.2,6.));
    float rind=fbm(uv*vec2(12.,28.));
    float speck=fbm(uv*77.);
    float rel=.044*(grooves-.5)+.029*(rind-.5)+.022*(speck-.5);
    float rad=length(e)+rel;
    float shoulder=smoothstep(.17,.33,x);
    float lip=exp(-sq((q.y-spar-.012)/.035))*shoulder;
    rad-=.31*lip;
    float z=sqrt(max(.0,1.-rad*rad));
    vec2 slope=vec2(.61*e.x,e.y)+vec2(.18*(speck-.5),.54*(grooves-.5)+.37*(rind-.5));
    vec3 n=normalize(vec3(side*(slope.x*sin(tilt)-slope.y*cos(tilt)),
                   -slope.x*cos(tilt)-slope.y*sin(tilt),z+.06));
    float seam=smoothstep(.0,.034,p.x);
    float diffuse=sat(.29+.79*dot(n,sun));
    float shine=pow(sat(dot(n,normalize(sun+vec3(0,0,1)))),19.);
    vec3 nut=mix(vec3(.13,.047,.006),vec3(.45,.45,.061),sat(grooves+.35*(rind-.5)-.31*ax));
    nut*=.48+.57*rind+.47*speck;
    nut*=.14+diffuse*(uLightMode==3?.26:1.);
    nut+=vec3(.09,.105,.058)*shine*(.26+speck);
    nut+=vec3(.75,.33,.042)*sq(1.-z)*sat(n.y-.7*n.x)*(uLightMode==3?2.:1.);
    nut*=.24+.76*seam;
    nut=mix(nut,wing,.72*lip*smoothstep(.285,.38,x));
    float shell=(rad-1.)*.105;
    c*=1.-.42*exp(-max(shell,0.)*65.)*smoothstep(.09,.22,x)*mask(d);
    float fade=aa+.016*shoulder*mask(d);
    return mix(c,nut,(1.-smoothstep(-fade,fade,shell))*mask(-p.x));
}
void main(){
    float a=6.2831853*fract(uTime/3.)-2.513274;
    float sway=.148*sin(a)+.037*sin(2.*a+.5);
    vec2 pivot=vec2(-.09,1.12);
    vec2 joint=pivot+turn(sway)*vec2(.09,-.63);
    aa=max(2./uResolution.y,2.67/uResolution.x)*(uCamMode==1?.40:1.);
    vec2 p=(gl_FragCoord.xy-uResolution*.5)*aa;
    vec3 c=grove(p)*(uLightMode==3?1.68:1.);
    if(uCamMode==1)p+=joint+vec2(.16,-.27);
    vec3 sun=normalize(vec3(-.58,.72,uLightMode==2?.06:.54));
    vec2 s=turn(-sway)*(p-pivot);
    float v=-s.y/.63;
    float h=s.x-.09*v-.024*sin(3.14159*v);
    float r=.012+.015*smoothstep(.84,1.,v);
    c=mix(c,vec3(.16,.17,.019)*(.77-.7*h/r+.36*fbm(s*vec2(460.,72.)))*(1.-.65*smoothstep(.87,1.,v)),mask(max(abs(h)-r,-s.y-.65)));
    vec2 local=turn(-sway-.075*sin(a-.7))*(p-joint);
    vec2 offset=aa*vec2(.24,.21);
    vec3 c1=fruit(c,local-offset,-1.,a,sun);
    vec3 c2=fruit(c,local+offset,-1.,a,sun);
    c=.5*(fruit(c1,local-offset,1.,a,sun)+fruit(c2,local+offset,1.,a,sun));
    c=max(c,vec3(.002));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

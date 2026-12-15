#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-11-sunflower-seed-head-packing
// Maturing capitulum. ACES fit after Krzysztof Narkowicz.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float pixel(){ return 2.0 / min(uResolution.x, uResolution.y); }
vec2 screen(){ return (gl_FragCoord.xy - 0.5*uResolution)*pixel(); }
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
const float tau=6.2831853;
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float sq(float a){return a*a;}
float gauss(float a){return exp(-a*a);}
vec3 L;
float px;
vec3 field(vec2 p){
    vec2 b=rot(.65)*p;
    float d=fbm(b*2.4+4.)+.18*p.y-.13*p.x;
    vec3 c=mix(vec3(.009,.022,.021),vec3(.12,.17,.049),pow(sat(d),3.));
    for(int j=0;j<3;j++){
        vec2 g=b*(3.+float(j)*1.7)+float(j)*12.;
        vec2 i=floor(g);
        float f=hash(i);
        float spot=length(fract(g)-.25-.5*vec2(f,hash(i+7.)));
        c+=vec3(.11,.125,.062)*smoothstep(.72,1.,hash(i-3.))*(1.-smoothstep(.07,.29,spot))*d*d;
    }
    float x=p.x-.22+.31*p.y+.13*p.y*p.y;
    float u=x/.079;
    float hair=noise2(vec2(410.*x,20.*p.y));
    vec3 stalk=vec3(.125,.19,.029)*(.55-.37*u+.26*hair)*smoothstep(.50,1.18,-p.y);
    return mix(c,stalk,(1.-smoothstep(.067,.082,abs(x)))*(1.-smoothstep(-.42,-.33,p.y)));
}
vec3 rays(vec3 col,vec2 p,float layer){
    float count=layer==0.?29.:24.;
    float base=round(atan(p.y,p.x+1.e-7)*count/tau+.37*layer);
    float top=-1.,second=-1.;
    vec3 outc=col;
    float unionAlpha=0.;
    for(int j=-2;j<=2;j++){
        float i=mod(base+float(j),count);
        vec2 id=vec2(i,layer+5.);
        float h=hash(id),k=hash(id+2.),m=hash(id+8.);
        float phi=(i-.37*layer+.32*(h-.5))*tau/count;
        mat2 R=rot(phi);
        vec2 q=p*R;
        float len=.39+.16*k-.057*layer;
        float t=sat((q.x-.59)/len);
        float bend=(m-.5)*.20*t*t+.034*t*sin(6.*t+13.*k);
        float w=(.067+.040*h)*pow(max(.0001,sin(3.14159*t)),.68)*(1.+.09*sin(12.*t+13.*h));
        float crinkle=fbm(vec2(t*8.,i+2.*layer));
        w*=1.+.16*(crinkle-.5)+.09*sin(19.*t+12.*k);
        bend+=.013*t*(crinkle-.5);
        float v=(q.y-bend)/w;
        float d=max(abs(q.y-bend)-w,max(.59-q.x,q.x-.59-len));
        if(d>px)continue;
        unionAlpha=max(unionAlpha,1.-smoothstep(-px,px,d));
        float z=h+.28*k;
        if(z<top){second=max(second,z);continue;}
        second=top;top=z;
        float flute=4.9*v+.83*sin(5.*t+7.*k)+k*5.;
        float vein=noise2(vec2(t*4.+i,v*19.+.69*sin(4.*t+k*5.)));
        float slope=.16*(crinkle-.5)+.57*sin(flute)+.22*sin(2.4*flute)+.16*(vein-.5)-.57*v+(h-.5)*1.26*t;
        vec3 n=normalize(vec3(R*vec2(1.17*sin(t*6.+8.*m)*t+.43*(crinkle-.5),slope),1.));
        float sun=.17+.99*sat(dot(n,L))+.44*sat(-L.z);
        vec3 dye=mix(vec3(.68,.113,.004),vec3(1.34,.665,.013),sat(t+.18*h+.11*vein));
        outc=dye*sun*(.60+.38*vein+.17*cos(flute)+.19*crinkle)*(.11+.89*smoothstep(.69,.92,q.x+.082*dot(R[0],L.xy)));
        outc+=vec3(.32,.17,.035)*gauss(d/.003)*t;
        outc*=mix(.42,1.,smoothstep(.65,.87,q.x+.077*dot(R[0],L.xy)))*(.84+.27*m);

    }
    return mix(col,outc*(second<0.?1.:.68+.18*sat(top-second)),unionAlpha);
}
vec2 growth(vec2 p){return p+.011*sin(7.*p.yx+1.)+.005*sin(13.*p+3.);}
vec3 disc(vec2 p){
    // Work in units of the spiral's radial scale.
    vec2 g=growth(p)*sqrt(1090.)/.704;
    float idx=dot(g,g);
    float d=12.,d2=12.,id=0.;
    vec2 v=vec2(0.),other=v,axis=vec2(1,0);
    for(int j=-144;j<=144;j++){
        float i=min(945.,floor(idx))+float(j);
        if(i<0.||i>=1090.)continue;
        float a=2.39996323*i;
        vec2 b=vec2(cos(a),sin(a));
        vec2 u=g-b*sqrt(i+.5);
        float dd=dot(u,u);
        if(dd<d){d2=d;other=v;d=dd;id=i;v=u;axis=b;}
        else if(dd<d2){d2=dd;other=u;}
    }
    float h=hash(vec2(id,4)),k=hash(vec2(id,7)),m=hash(vec2(id,1));
    float edge=min(1.04-sqrt(d),.5*(d2-d)/max(.01,length(other-v)));
    float rad=.65*sqrt(d)+.35*(1.-edge);
    mat2 R=rot((h-.5)*.72)*mat2(axis,vec2(-axis.y,axis.x));
    vec2 q=v*R;
    float fiber=noise2(q*vec2(3,24)+id);
    float stripe=abs(q.y+.06*sin(4.*q.x+7.*k))*(1.+.29*q.x);
    float ivory=gauss((stripe-.32-.12*h)/(.064+.117*k));
    vec3 shell=mix(vec3(.036,.021,.017),vec3(.076,.047,.029),h);
    shell+=vec3(.34,.27,.17)*ivory*(.045+.87*m*m);
    float fleck=noise2(q*10.+id);
    shell*=.53+.62*fiber+.29*fleck;
    shell+=vec3(.23,.14,.064)*gauss(length(q-vec2(.51,.05))/.134)*fiber;

    vec2 slope=v*.79+.27*(v-other)*smoothstep(.50,.90,rad);
    vec3 n=normalize(vec3(slope+p*.76+R*vec2(.21*(k-.5),.21*(fiber-.5)),1.07-.69*rad*rad));
    vec3 H=normalize(L+vec3(0,0,1));
    float spec=pow(sat(dot(n,H)),29.);
    vec3 c=shell*(.29+1.22*sat(dot(n,L)))+vec3(.091,.085,.077)*spec;
    float age=sqrt(id/1090.)+.11*(k-.5)+.19*(fbm((g-v)*.2)-.5);
    // Staggered anthesis, drying corolla and projecting anthers.
    float dry=smoothstep(.32,.58,age);
    if(age<.56 || (age<.89 && m>.935)){
        vec2 f=q-.34*vec2(h-.5,k-.5);
        float a=atan(f.y,f.x+.0001);
        float l=length(f);
        float lobes=cos(a*5.+6.*h+1.3*noise2(f*4.+id));
        float opening=smoothstep(.08,.29,age)*(1.-.65*dry);
        float lip=.29+.29*opening+.093*lobes+.19*(k-.5)+.095*(fleck-.5);
        vec3 gold=mix(vec3(.24,.063,.007),vec3(1.15,.391,.013),h);
        gold=mix(gold,vec3(.27,.087,.022),dry);
        vec3 fn=normalize(vec3(R*(f*(l-lip)*19.+vec2(fleck-.5,fiber-.5))+p,.58));
        float flare=gauss((l-lip)/(.082+.13*m));
        vec3 flower=gold*(.12+flare*(.54+.5*fiber+.27*lobes))*(.19+1.34*sat(dot(fn,L)));
        vec2 tip=f-vec2(.24*k-.11,.19*m);
        float pollen=gauss(length(abs(tip)-vec2(.08,.028))/.088);
        flower+=vec3(1.67,1.,.16)*pollen*(.15+fleck)*(1.-.86*dry);
        c=mix(c,flower,(1.-smoothstep(.63,.94,l))*(1.-.48*dry));
    }
        // A low key leaves a wider penumbra on the recessed side of each hull.
    vec2 boundary=(v-other)/max(length(v-other),.001);
    float incoming=sat(dot(boundary,L.xy));
    float low=1.-sat(L.z);
    float cover=incoming*(.12+.31*low+.16*(1.-k));
    float ao=smoothstep(-.014,.21,edge);
    c*=1.-.65*incoming*(1.-smoothstep(.0,.14+cover,edge));

    vec3 chaff=vec3(.039,.017,.005)*(.41+fleck)*(.44+1.18*smoothstep(.66,.724,length(growth(p))));
    return mix(chaff,c,ao);
}
void main(){
    float phase=tau*fract(uTime/3.);
    float a=1.63-.99*cos(phase);
    L=normalize(vec3(cos(a),sin(a),.78+.32*sin(phase)));
    if(uLightMode==2)L=normalize(vec3(-1,.23,.13));
    if(uLightMode==3)L=normalize(vec3(.2,1,-.6));
    float scale=uCamMode==1?.375:1.052;
    px=pixel()*scale;
    vec2 p=screen()*scale+(uCamMode==1?vec2(.31,.04):vec2(0));
    vec2 q=rot(-.24)*(p-vec2(-.027,.024));
    q.y/=.872;
    L.xy=rot(-.24)*L.xy;
    float r=length(q);
    float rim=.722+.021*(fbm(q*63.)-.5)+r-length(growth(q));
    vec3 col=field(p);
    if(r>rim-px){
        col=rays(col,q,0.);
        col=rays(col,q,1.);
    }
    if(r<rim+px)col=mix(disc(q),col,smoothstep(-px,px,r-rim));
    col=pow(clamp(col*(2.51*col+.03)/(col*(2.43*col+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}

#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-06-hanging-aerial-roots
// Banyan | descending adventitious roots, branching rootlets and pale growing tips.
precision highp float;
precision highp int;
uniform float uTime,uOpen;
uniform int uLightMode;
uniform int uCamMode;
// ACES approximation by Krzysztof Narkowicz.
uniform vec2 uResolution;
out vec4 fragColor;

const float PI=3.14159265;
const float TAU=6.28318531;
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
float gauss(float x){return exp(-x*x);}
float px,phase,mask;
vec3 sun;
float rnd(float s){return hash(vec2(s,4.3));}
float axis(float x){return .64+.14*x+.085*sin(3.4*x)+.026*cos(8.*x)+.043*(noise2(vec2(9.*x,2.))-.5);}
float rad(float x){return .194-.057*x+.035*noise2(vec2(x*8.,7.))+.04*gauss((x+.24)*6.);}
float dap(vec2 p){return .24+1.3*smoothstep(.35,.68,fbm(p*3.8+4.));}
vec3 grove(vec2 p){
    float f=fbm(1.9*p+8.);
    float gap=gauss((p.x+.05)*1.18)*gauss((p.y+.18)*1.4);
    vec3 c=mix(vec3(.004,.023,.021),vec3(.158,.217,.068),smoothstep(.22,.81,f));
    c+=gap*vec3(.16,.21,.148);
    for(int i=0;i<3;i++){
        float j=float(i);
        vec2 q=p*(3.6+j*2.7)+j*18.;
        vec2 a=floor(q);
        vec2 d=fract(q)-.5-.25*(vec2(hash(a),hash(a+6.))-.5);
        float m=smoothstep(.53,.91,hash(a-3.))*(.22+gap)*f*.61;
        c+=vec3(1.,.96,.6)*m*(1.-smoothstep(.11,.368,length(d)));
    }
    for(int i=0;i<18;i++){
        float j=float(i),s=rnd(j+92.);
        float x=3.*(rnd(j+39.)-.5)+(.5-s)*(.04+.66*step(.76,s))*p.y+.025*sin(4.*p.y+j);
        float r=.014+.11*s*s;
        c=mix(c,vec3(.009,.022,.017),.72*(1.-smoothstep(r*.3,r+.08,abs(x-p.x))));
    }
    // A second, defocused root curtain in the shade across the glade.
    for(int i=0;i<28;i++){
        float j=float(i);
        float x=.218+1.08*sin(floor(j*.205)*4.1)+.26*(rnd(j+147.)-.5);
        float d=.78-p.y;
        x+=.023*sin(j+6.*d)+.064*d*(rnd(j+23.)-.5)+.033*d*sin(phase-d-x);
        float fade=smoothstep(d,d+.16,.47+1.82*rnd(j+381.));
        c=mix(c,vec3(.024,.028,.014),.48*fade*gauss((p.x-x)/(.017+.028*rnd(j+22.))));
    }
    return c*(.4+.66*gap+.24*f);
}
float relief(vec2 p){
    vec2 q=p*vec2(7.,43.);
    q.y+=3.*fbm(p*7.)+.46*noise2(p*56.);
    return .68*fbm(q)+.22*noise2(q*vec2(4.,3.))+.1*noise2(p*226.);
}
vec3 wood(vec3 c,vec2 p){
    float x=p.x,y=p.y-axis(x),r=rad(x);
    if(abs(y)>r+.075)return c;
    float m=fbm(p*14.)+.21*fbm(p*117.);
    float moss=smoothstep(.50,.69,m+.29*y/r-.12);
    float h=relief(p);
    r+=.048*(h-.5)+.034*moss;
    float v=clamp(y/r,-1.,1.);
    float slope=(axis(x+.003)-axis(x-.003))/.006;
    vec3 n=normalize(vec3(-slope*v,v,sqrt(max(0.,1.-v*v)))+
        vec3(h-relief(p+vec2(.002,0)),h-relief(p+vec2(0,.002)),0.)*3.7);
    float l=sat(dot(sun,n))*dap(p);
    vec3 bark=mix(vec3(.044,.017,.009),vec3(.45,.302,.191),smoothstep(.32,.77,h));
    bark=mix(bark,vec3(.079,.133,.021)*(.12+1.1*noise2(p*280.)+.63*fbm(p*77.)),moss);
    vec3 color=bark*(vec3(.148,.172,.19)+vec3(1.55,1.31,.86)*l)*(.36+h)*(.60+.4*smoothstep(-1.,-.56,v));
    return mix(c,color,1.-smoothstep(-px,px,abs(y)-r));
}
// Shared bending field evaluated in distance down the parent.
float wind(float y,float x){
    float a=phase-1.36*y-1.1*x;
    return .091*y*y/(.66+y)*(sin(a)+.24*sin(2.*a+.7));
}
float path(float d,float s){
    return (rnd(s)-.5)*.178*(1.-exp(-8.*d))+
      .048*(noise2(vec2(4.2*d,s)) - noise2(vec2(0,s)))+
      .013*(noise2(vec2(16.*d,s))-noise2(vec2(0,s)));
}
void fibre(inout vec3 c,float dx,float d,float len,float r,float s,float ao,float light){
    if(abs(dx)>r+px || d<0. || d>len+px)return;
    float u=clamp(dx/r,-1.,1.);
    float tip=smoothstep(-.074,-.004,d-len);
    vec2 st=vec2(u*r*225.+s,d*21.);
    st.x+=.83*noise2(vec2(s,d*23.));
    float grain=fbm(st);
    float pores=noise2(vec2(st.x*1.6+.55*grain,d*243.+.43*noise2(st*3.)));
    float fleck=smoothstep(.76,.94,pores+.17*(grain-.5));
    float groove=grain-fbm(st+vec2(.31,0));
    vec3 n=normalize(vec3(u+1.18*groove+.34*(pores-.5),-.12*tip+.29*(pores-.5),sqrt(max(.001,1.-u*u))));
    float l=sat(dot(n,sun))+(uLightMode==3?.39*abs(u):0.);
    vec3 a=mix(vec3(.095,.032,.015),vec3(.44,.193,.088),.45*rnd(s+5.)+.55*grain);
    a*=.43+1.08*grain+.32*(pores-.5);
    a+=vec3(.134,.088,.05)*fleck;
    a=mix(a,vec3(.94,.69,.334),tip*.94);
    vec3 color=(a*(vec3(.21,.203,.216)+vec3(1.53,1.21,.82)*l*light)
      +vec3(.21,.16,.11)*pow(max(0.,dot(n,normalize(sun+vec3(0,0,1)))),23.)*light)*ao;
    float dist=length(vec2(dx,max(0.,d-len+r)))-r;
    float alpha=sat(.5-dist/(1.28*px))*min(1.,2.*r/px);
    mask=mix(mask,1.,alpha); c=mix(c,color,alpha);
}
void tuft(inout vec3 c,vec2 p,float x,float len,float count,float seed,float light,bool front){
    if(abs(p.x-x)>.71 || p.y>axis(x))return;
    for(int i=0;i<9;i++){
        float j=float(i);
        if(j>=count)break;
        if(front!=(i==2 || i==4))continue;
        float s=seed+j*13.;
        float bx=x+.21*(rnd(s+1.)-.5);
        float d=axis(bx)-rad(bx)+.068-p.y;
        float L=len*(.29+.72*rnd(s+2.));
        if(i==2)L=len;
        if(d<0.||d>L+.345)continue;
        float dx=p.x-bx-wind(d,x)-path(d,s);
        float base=i==2?.026:.005+.012*rnd(s+3.);
        float r=base*(1.-.83*sat(d/L))*(.82+.36*noise2(vec2(s,d*23.)))+.037*exp(-16.*d);
        if(front){
            // Collar grows from below the bark, flaring across its lower face.
            float rise=smoothstep(.0,.065,d);
            r*=.19+.81*sqrt(rise);
            if(d<.15){
                float contact=gauss(dx/(r+.012))*smoothstep(.0,.045,d);
                c*=1.-.66*contact*(1.-smoothstep(.074,.15,d));
            }
        }
        float ao=(.29+.71*smoothstep(.04,.36,d))*(.54+.46*j/count);
        if(abs(dx)<.275){
            for(int k=0;k<7;k++){
                float b=s+float(k)*7.51;
                if(rnd(b+9.)>base*44.)continue;
                float start=(.11+.71*rnd(b+4.))*L;
                float t=d-start,ell=.054+.28*rnd(b+6.);
                if(t<0.||t>ell+px)continue;
                float side=sign(rnd(b+8.)-.5);
                float off=side*(.021+.079*rnd(b+12.))*(1.-exp(-(9.+26.*rnd(b+10.))*t));
                off+=.019*(noise2(vec2(t*20.,b))-noise2(vec2(0.,b)))+.009*(noise2(vec2(t*63.,b))-noise2(vec2(0.,b)));
                off+=.47*(path(t,b+3.)-path(d,s)+path(start,s));
                if(ell>.195){
                    float a=t-.43*ell;
                    float e=.052+.059*rnd(b+1.);
                    float split=side*(.035*(1.-exp(-28.*max(0.,a)))+.32*path(max(0.,a),b));
                    if(a>=0. && a<e)fibre(c,dx-off-split,a,e,.0019*(1.-.72*a/e),b+6.,ao,light);
                }
                fibre(c,dx-off,t,ell,(.002+.0036*rnd(b+19.))*(1.-.78*t/ell),b,ao,light);
            }
        }
        if(d<L)c*=1.-mask*.58*gauss((dx+sign(sun.x)*.89*r)/(r+.006))*smoothstep(.0,.024,L-d);
        vec3 under=c;
        fibre(c,dx,d,L,r,s,ao,light);
        if(front)c=mix(under,c,smoothstep(.0,.048,d));
    }
}
void main(){
    px=2./uResolution.y*(uCamMode==1?.405:1.);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?vec2(-.29,.095):vec2(0));
    phase=TAU*fract(uTime/3.);
    sun=normalize(uLightMode==3?vec3(-.8,.33,-.74):uLightMode==2?vec3(1.,.18,.09):vec3(-.84,.55,.53));
    vec3 c=grove(p);
    float light=dap(p);
    mask=0.;
    for(int layer=0;layer<2;layer++){
    bool front=layer==1;
    if(front)c=wood(c,p);
    tuft(c,p,-1.18,1.66,7.,21.,light,front);
    tuft(c,p,-.84,.85,4.,43.,light,front);
    tuft(c,p,-.30,1.19,9.,56.,light,front);
    tuft(c,p,.078,.74,3.,88.,light,front);
    tuft(c,p,.49,1.43,6.,109.,light,front);
    tuft(c,p,.92,.83,3.,158.,light,front);
    tuft(c,p,1.20,1.88,6.,211.,light,front);
    }
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

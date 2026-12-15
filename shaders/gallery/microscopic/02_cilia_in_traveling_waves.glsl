#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float TAU=6.28318530718;
float tm,px;
vec3 ice, amber, rose;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 p){
    uvec2 k=uvec2(ivec2(p));
    uint a=k.x*1597334677u+k.y*3812015801u;
    a=(a^(a>>16))*2246822519u;
    a=(a^(a>>13))*3266489917u;
    return float(a^(a>>16))*2.3283064e-10;
}
float noise(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float ridge(float x){return -.203+.165*x+.034*cos(6.*x+.6)+.008*sin(19.*x);}
vec3 film(vec3 c){
    return clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
}
// Out-of-focus inclusions, kept inside their cells.
vec3 motes(vec2 p,float scale,float layer){
    vec2 q=p*scale+layer;
    // Local drift reverses with the beat and falls away above the tips.
    float flow=2.*tm+TAU*(1.19*p.x-.14*p.y+.285);
    q+=scale*.031*bell((p.y-.04)*3.)*vec2(cos(flow),.5*sin(flow));
    q+=.085*vec2(sin(tm+layer),cos(tm+layer));
    vec2 id=floor(q);
    float h=hash(id), r=.012+.153*h*h;
    vec2 v=fract(q)-.24-.52*vec2(hash(id+83.),hash(id-33.));
    float d=length(v)/r;
    return mix(ice,amber,hash(id+13.))*(.3+.7*hash(id-6.))*
        (.34*bell(d*1.6)+.13*bell((d-.76)*5.))/(1.+50.*r);
}
// Tangent angle along the axoneme. During recovery the bend migrates distally.
float stroke(float a,float s,float curl){
    float t=fract(a);
    float drive=smoothstep(.002+.126*s,.438+.134*s,t);
    float fold=smoothstep(.432+.352*s,.628+.352*s,t);
    return -1.21+2.43*(drive-fold)+.24*sin(TAU*(t-s*.69))
         +curl*s*(1.-s)*(.55-s);
}
vec3 row(vec3 col,vec2 p,float z,float blur,float gain){
    bool front=z<0.;
    float spacing=front?.039:.027;
    if(gain<.001 || p.y<ridge(p.x)-.12)return col;
    float center=floor(p.x/spacing);
    const int N=16;
    for(int j=-21;j<=21;j++){
        vec2 id=vec2(center+float(j),z);
        float h=hash(id+9.),h2=hash(id+44.),h3=hash(id-51.);
        float x=(id.x+.42*h+.28*z)*spacing;
        vec2 root=vec2(x,ridge(x)+(front?-.021+.019*(h3-.5):.012*z-.014+.005*(h2-.5)));
        vec2 v=p-root;
        float len=(.427+.096*h2)* (front?.86:1.-.055*abs(z));
        float b=blur+.003*sq(x+.11)+.00042*h3;
        if(dot(v,v)>sq(len+.015+3.*b)||v.y<-.13)continue;
        float a=tm/TAU*2.+x*1.19+.041*z+.012*h+.022*sin(x*11.+z)+.172;
        float tilt=-.165+.155*sin(6.*x+.6)+.072*(h-.5);
        float arc=0.,best=1.,side=0.;
        vec2 pos=vec2(0),axis=vec2(0,1);
        float curl=5.5*(h3-.5);
        float prev=tilt;
        float ds=len/float(N)*(1.-.085*sq(sin(TAU*a+h)));
        float theta=0.;
        float reach=.025+3.*b;
        for(int k=0;k<N;k++){
            float s=float(k+1)/float(N);
            float ang=stroke(a,s,curl)+tilt;
            ang=mix(tilt,ang,smoothstep(-.025,.129,s));
            float mid=.5*(prev+ang);
            vec2 dir=vec2(sin(mid),cos(mid));
            
            vec2 w=v-pos;
            if(dot(w,w)>sq((float(N-k))*ds+reach))break;
            float u=clamp(dot(w,dir)/ds,0.,1.);
            // Local quadratic sagitta recovers curvature between tangent samples.
            vec2 dv=w-u*dir*ds+.5*ds*u*(1.-u)*(ang-prev)*vec2(dir.y,-dir.x);
            float d=dot(dv,dv);
            if(d<best){
                best=d; arc=s+(u-1.)/float(N);
                theta=mix(prev,ang,u);
                side=dot(dv,vec2(dir.y,-dir.x));
            }
            pos+=dir*ds;
            prev=ang;
        }
        float rad=(.0047+.0019*h3)*(1.-.27*arc-.25*smoothstep(.87,1.,arc)+.22*bell(arc*20.));
        float d=sqrt(best);
        float aa=px*.64+b;
        if(d>rad+3.*aa+.012)continue;
        axis=vec2(sin(theta),cos(theta));
        float f=side/rad;
        float flowLight=.5+.5*sin(14.*arc+4.*h+tm*2.+TAU*x);
        float depth=.28+.72*flowLight;
        float core=bell((f+.16*sin(19.*arc+5.*h))*6.);
        float halo=bell(d/(rad*2.8+aa));
        float pearl=bell((arc-.98)*53.);
        float glancing=bell((axis.x+.18)*4.);
        float facing=dot(axis,uLightMode==2?vec2(.23,.97):vec2(.82,.57));
        float footprint=px/rad;
        float edge=bell((f+.64)*3.55);
        float glint=bell((f-.56)*4.8);
        float scatter=.29+.71*sq(facing);
        float grain=noise(vec2(arc*110.,id.x+z*23.));
        vec3 body=ice*(.03+.125*scatter+.17*bell(f*3.));
        body+=ice*(.065+.54*scatter)*glint;
        body+=amber*(.023+.84*edge+.09*bell((f+.38)*6.))*(.18+1.47*sq(axis.y));
        // Integrate the narrow rims across the footprint at thumbnail scale.
        vec3 filtered=ice*(.15+.26*scatter)+amber*.32*(.19+1.85*sq(axis.y));
        body=mix(body,filtered,smoothstep(.19,1.06,footprint));
        if(uLightMode==3)body=body*.44+amber*(.17+.53*smoothstep(.32,.98,abs(f)));
        body*=.56+.61*depth;
        body+=ice*(.09+.22*grain)*core*depth;
        body+=amber*(.24*pearl+1.2*glancing*edge)*depth;
        body+=rose*.34*bell(arc*5.);
        body=mix(body,mix(ice,amber,.31)*(.21+.21*scatter),smoothstep(.0006,.009,b));
        body*=gain*(.65+.42*h+.23*grain)*(.20+.8*smoothstep(-.025,.28,v.y));
        float cover=(1.-smoothstep(rad-aa,rad+aa,d))*min(1.,rad*1.6/aa);
        float opacity=(.66+.26*smoothstep(.08,.85,abs(f)))*min(1.,gain*8.);
        if(front){
            // Basal collar and contact shadow on the near face of the ridge.
            vec2 q=v*vec2(66.,100.);
            float r=length(q)*(.99+.48*h)+.28*(grain-.5);
            col*=1.-.63*bell(r*.91)*gain;
            col+=gain*(rose*.066+amber*.085*max(q.x,0.))*bell((r-.76)*3.1)*(.59+.38*h3);
            opacity*=smoothstep(-.002,.019,arc);
        }
        col=mix(col,body,cover*opacity)+gain*ice*.019*halo*rad/(rad+aa);
    }
    return col;
}
// Granules in the apical cortex
vec3 grains(vec2 p){
    vec2 i=floor(p),q=fract(p)-.5;
    float h=hash(i);
    q+=.33*(vec2(hash(i+12.),hash(i-5.))-.5);
    float d=length(q)/(.085+.225*h);
    return vec3(bell(d*1.4),bell((d-.79)*5.),bell(length(q+vec2(.06,-.09))*22.)*h);
}
vec3 cortex(vec3 c,vec2 p){
    float y=ridge(p.x)-p.y;
    if(y<-.06)return c;
    vec2 q=vec2(p.x,y);
    float m=noise(q*29.)*.58+.28*noise(q*83.)+.14*noise(q*233.);
    float t=y+.024*(m-.5)+.008;
    float l=noise(q*vec2(13,21));
    vec2 uv=q+.013*vec2(m,noise(q*48.));
    vec3 g=grains(uv*25.)+.59*grains(uv*62.)+.33*grains(uv*151.);
    float focus=bell(t*8.);
    float lobes=sin(uv.x*35.+2.6*noise(uv*10.)+uv.y*4.);
    float seam=bell(5.*(lobes+.84));
    float light=.35+.65*bell((uv.x+.08)*2.9);
    vec3 pigment=mix(rose,ice,.48*l);
    vec3 base=pigment*(.044+.52*m*m)*(.16+.84*l)*(.22+.78*focus);
    base*=1.-.5*g.x*focus;
    base*=.86+.46*lobes;
    base+=rose*.105*bell((lobes+.47)*6.)*focus*m;
    base+=amber*.36*bell((t-.012)*100.)*sq(noise(uv*150.));
    base+=rose*.12*bell(t*19.)*noise(uv*233.);
    base*=1.-.54*seam;
    base+=(amber*.22*g.y+ice*1.06*g.z)*focus*(.19+m*m);
    base+=mix(amber,rose,m)*bell(t*118.)*(.12+1.7*m*m);
    base+=ice*.17*bell((t-.017)*77.)*l;
    return mix(c,base*light+.006,smoothstep(-.003,.003,t));
}
void main(){
    tm=TAU*fract(uTime/3.);
    px=(uCamMode==1?.4:1.)/uResolution.y;
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(.072,-.065);
    ice=vec3(.14,.76,1.);
    amber=vec3(1.,.55,.18);
    rose=vec3(.88,.185,.15);
    if(uLightMode==2){ice=vec3(.085,.38,.57);amber=vec3(1.65,.66,.21);}
    if(uLightMode==3){ice=vec3(.28,.72,.92);amber=vec3(1.7,1.34,.68);rose=vec3(.36,.19,.39);}
    float field=noise(p*3.+vec2(.13*sin(tm),.11*cos(tm)))+.29*noise(p*8.);
    vec3 c=vec3(.006,.013,.026)+ice*(.008+.24*field*field)*bell((p.x+.38)*2.);
    if(uLightMode==3)c+=amber*.37*bell(length((p-vec2(.2,.08))*vec2(3.,5.)));
    c+=amber*.048*field*bell(length(p-vec2(.45,.4))*3.);
    c+=motes(p,5.,7.)*.81+motes(p,13.,22.)*.5+motes(p,29.,36.)*.24;
    if(p.y>ridge(p.x)-.009){
    c=row(c,p,4.,.021,.16);
    c=row(c,p,2.,.010,.24);
    c=row(c,p,1.,.004,.41);
    c=row(c,p,0.,.00032,1.18);
    }
    c=cortex(c,p);
    c=row(c,p,-1.,.00014,1.04*(1.-uOpen));
    c*=1.-.49*smoothstep(.28,.92,length(p));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=pow(film(c*.91+.006),vec3(.45455));
    fragColor=vec4(c+(hash(gl_FragCoord.xy)-.5)*.014,1.);
}

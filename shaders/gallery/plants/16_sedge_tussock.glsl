#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-16-sedge-tussock
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// Smooth minimum/maximum and tetrahedral SDF gradient after Inigo Quilez (MIT).
// Wind spring & inverse rest-pose mapping adapted from common/wind.glsl.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Hash, 2D/3D Noise & SDF Primitives
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Orthographic field study. Coordinates measured in frame heights.
float px,phase,clockT,stone;
vec2 p;
vec3 col,light;
float foliage;
float sat(float v){return clamp(v,0.,1.);}
float sq(float v){return v*v;}
float h(float n){return hash12(vec2(n,42.1));}
float n(vec2 q){return noise2(q);}
float moss(vec2 q){return .48*n(q)+.27*n(q*2.31)+.16*n(q*5.71)+.09*n(q*13.8);}
float wake(float x){
    float a=acos(clamp(-x/.512,-1.,1.))/PI*.91;
    float past=clockT<a?0.:clockT<1.82-a?a:1.82-a;
    float t=max(0.,clockT-past)*5.4;
    return max(1.-smoothstep(.045,.136,abs(x-stone)),float(past>0.)*(1.-smoothstep(.495,.512,abs(x)))*(1.+t)*exp(-t)*(1.-smoothstep(2.48,3.,clockT)));
}
vec3 diagnostic(vec3 c,vec3 norm,float pressure){
    if(uOpen<.5)return c;
    return p.x<0.?mix(vec3(.05,.07,.075),vec3(.95,.21,.027),pressure):.35+.31*norm;
}
void marsh(){
    vec2 q=p;
    float sun=exp(-3.*dot(q-vec2(-.47,.91),q-vec2(-.47,.91)));
    float fog=moss(q*3.5);
    col=mix(vec3(.018,.042,.041),vec3(.095,.147,.091),fog*fog*1.8)+sun*vec3(.18,.136,.062);
    for(int i=0;i<42;i++){
        float f=float(i),x=h(f)*1.7-.85;
        float d=abs(q.x-x+(h(f+50.)-.5)*q.y*.53);
        col=mix(col,vec3(.016,.038,.019)+vec3(.34,.29,.08)*sq(h(f+22.))*sun,.42*(1.-smoothstep(.0,.033+.065*h(f+72.),d)));
    }
    float water=1.-smoothstep(.18,.46,q.y+.1*n(q*5.));
    float r=moss(q*vec2(7.,105.));
    col=mix(col,vec3(.027,.058,.066)+vec3(.19,.24,.24)*r*r+vec3(.73,.58,.31)*smoothstep(.61,.85,r)*sun,water);
    for(int i=0;i<34;i++){
        float f=float(i);
        vec2 b=vec2(h(f+74.)*1.6-.8,.23+.76*h(f+28.));
        float rad=.006+.027*h(f+88.);
        col+=vec3(.38,.32,.19)*sun*sq(h(f+19.))*(1.-smoothstep(rad*.5,rad*1.45,length(q-b)));
    }
    float bed=.12+.085*exp(-sq(q.x*4.))+.085*(moss(q*11.)-.5);
    float m=moss(q*87.),a=moss(q*29.);
    float pressure=wake(q.x)*exp(-sq((q.y-.071)*25.));
    float shadow=exp(-sq((q.x-.045)*3.7)-sq((q.y-.152)*10.));
    vec3 grass=mix(vec3(.036,.022,.011),vec3(.106,.123,.043),smoothstep(.34,.74,a*.5+m*.5));
    grass*= (.35+1.7*m*m*m)*(1.-.94*shadow)*(.74-.49*q.x)*(1.-.55*pressure);
    grass*=1.-.94*exp(-sq((q.x-stone)*12.)-sq((q.y-.069)*49.));
    col=mix(col,grass,smoothstep(-.014,.014,bed-q.y+.035*(m-.5)-.012*pressure));
    col=diagnostic(col,vec3(0,1,0),pressure);
}
void pebble(){
    vec2 v=(p-vec2(stone,.131))/.068;
    float d=length(v);
    if(d>1.+px/.068)return;
    vec3 N=vec3(v,sqrt(max(0.,1.-d*d)));
    float ang=stone/.068;
    vec2 uv=mat2(cos(ang),sin(ang),-sin(ang),cos(ang))*v;
    float g=moss(uv*6.)+.35*n(uv*65.);
    vec3 c=mix(vec3(.042,.045,.046),vec3(.19,.17,.143),g*g);
    c*=(.18+max(0.,dot(N,light)))*smoothstep(-1.35,-.38,N.y);
    c+=vec3(.1)*pow(max(0.,dot(N,normalize(light+vec3(0,0,1)))),30.);
    col=mix(col,diagnostic(c,N,0.),1.-smoothstep(-px,px,(d-1.)*.068));
}
// A spike grows from a station on the actual flexible culm.
void spike(vec2 root,vec2 A,vec2 B,float id){
    if(length(p-root-A-B)>.293)return;
    for(int j=2;j>=0;j--){
        float f=float(j),side=j==1?-1.:1.;
        float t=1.-(.063+f*(.062+.016*h(id)))/length(A+2.*B);
        vec2 point=root+t*(A+t*B);
        vec2 axis=normalize(A+2.*t*B);
        axis=normalize(axis+side*vec2(axis.y,-axis.x)*f*(.13+.17*h(id+f)));
        vec2 q=p-point;
        q=vec2(dot(q,vec2(axis.y,-axis.x)),dot(q,axis));
        float L=(.064-.007*f)*(.88+.22*h(id+23.+f));
        float W=(.0065+.001*f)*(.8+.37*h(id+14.));
        if(abs(q.x)>.024+px||q.y<-.003||q.y>L+.015)continue;
        float y=q.y/L;
        if(j>0){
            float u=sat(y*1.54);
            float bract=abs(q.x+side*.021*u*u)-.00165*(1.-u);
            bract=max(bract,max(-q.y,q.y-L*.65));
            col=mix(col,vec3(.17,.19,.026),1.-smoothstep(-px,px,bract));
        }
        float d=length(q-vec2(0,clamp(q.y,0.,L)))-.0012;
        vec3 c=vec3(.12,.067,.013);
        float opacity=1.-smoothstep(-px,px,d);
        // Staggered ranks of overlapping glumes, tapering at both ends.
        for(int k=0;k<4;k++){
            float rank=float(k);
            float lateral=(rank-1.5)*.51;
            if(k==1)lateral=.76;
            if(k==3)lateral=-.255;
            float v=8.*y-.38*mod(rank,2.)-.08*rank;
            for(int m=0;m<2;m++){
                float row=floor(v)-float(m);
                if(row<0.||row>7.)continue;
                float seed=h(row+id*3.+17.*rank+f*7.);
                float u=(v-row)*(.51+.12*seed);
                float swell=.28+.72*sin(PI*(row+.5)/8.);
                float x=(q.x/W-lateral*swell*(.7+.6*u)-.17*(seed-.5))/.42;
                float r=sqrt(max(0.,1.-sq(2.*u-1.)))*(1.16-.72*u);
                float edge=max(abs(x)-r,max(-u,u-1.)*3.)*W*.42;
                float alpha=1.-smoothstep(-px*.76,px*.76,edge);
                float glint=.1+.58*seed+.24*sat(u)+.31*exp(-sq(x*6.))+.12*n(q*800.);
                vec3 tint=mix(vec3(.061,.014,.005),vec3(.47,.224,.049),glint*glint);
                tint+=vec3(.24,.14,.051)*smoothstep(-.001,0.,edge)*sat(u*2.);
                tint*=(.77-.5*lateral)*(.72+.48*h(id+f+19.))*(uLightMode==3?1.6:1.);
                c=mix(c,tint,alpha);
                opacity=max(opacity,alpha);
            }
        }
        col=mix(col,diagnostic(c,vec3(q.x/W,0,1),0.),opacity);
    }
}
// A strip of moss with short shoots rooted in depth order.
void turf(){
    if(p.y>.23)return;
    for(int row=0;row<14;row++){
        float depth=float(row)/14.;
        float cell=floor(p.x*103.);
        for(int k=-4;k<=4;k++){
            float id=cell+float(k)+float(row)*211.;
            float x=(cell+float(k)+h(id))/103.;
            float base=.112-.145*depth+.034*(n(vec2(x*26.,depth*5.))-.5);
            float m=exp(-sq(x*5.));
            float bend=wake(x)*exp(-sq((base-.068)*24.));
            vec2 a=vec2(x,base);
            vec2 v=vec2((h(id+1.)-.5)*.046+.017*bend,(.013+.056*h(id+9.)+.022*m)*(1.-.69*bend));
            float t=sat(dot(p-a,v)/dot(v,v));
            float d=length(p-a-v*t)-(.0006+.0016*h(id+2.))*(1.-t*t);
            float opacity=1.-smoothstep(-px,px,d);
            vec3 c=mix(vec3(.022,.033,.012),vec3(.225,.207,.044),sq(h(id+57.)));
            c*= (.28+1.14*t*t)*(.87-.61*m-.44*x)*(1.-.72*bend);

            float dist=length(p-vec2(stone,.131));
            if(base>.057)opacity*=smoothstep(.067,.069,dist);
            c*=1.-.84*exp(-sq((x-stone-.022)*12.)-sq((base-.054)*19.));
            col=mix(col,diagnostic(c,normalize(vec3(v.y,-v.x,.03)),bend),opacity);
        }
    }
}
void blade(float i){
    float group=floor(i/6.),a=h(group+63.),b=h(i+141.),e=h(i+310.),r=h(i+17.);
    float front=i/168.;
    bool stem=mod(i,24.)==2.;
    float old=stem?0.:smoothstep(.65,1.,r);
    vec2 root=vec2((a-.5)*.268+(e-.5)*.043,.159-.057*front+.012*b);
    float side=b>.5?1.:-1.;
    float reach=stem?(e-.56)*.62:side*(.037+.42*abs(b-.5)*2.)*(.7+.3*e);
    float height=stem?.565+.183*r:(.39+.47*e)*(1.-.51*old)*(1.-.21*front);
    float drop=stem?0.:height*(.13+.77*abs(2.*b-1.)+.28*h(i+90.));
    drop=min(drop,height+root.y-.081);
    float w=stem?.0031:mix(.003,.008,h(i+4.));
    float load=wake(root.x)*smoothstep(.58,1.,front)*(stem?.15:1.);
    float gust=sin(phase-.9*root.x-.47*e)+.29*sin(phase*2.+a);
    float drift=(.102*gust+.012*sin(phase*3.+i))*height+.079*load;
    vec2 A=vec2(.21*reach,height);
    // Correct vertical extension for the horizontal bend of the stem.
    float shorten=(sqrt(height*height+sq(reach+drift))-length(vec2(height,reach)));
    vec2 B=vec2(.79*reach+drift,-.19*load*height-shorten*(stem?1.:.42));
    vec2 C=vec2(0.,-drop);
    vec2 tip=root+A+B+C;
    if(stem)spike(root,A,B,i);
    vec2 q=p-root;
    if(q.y<min(0.,tip.y-root.y)-.012||q.y>height+.012||q.x<min(0.,A.x)+min(0.,B.x)-.012||q.x>max(0.,A.x)+max(0.,B.x)+.012)return;
    float best=100.,s=0.;
    vec2 prev=vec2(0);
    for(int k=1;k<=10;k++){
        float t=float(k)*.1;
        vec2 cur=t*(A+t*(B+t*C)),v=cur-prev;
        float u=sat(dot(q-prev,v)/max(dot(v,v),1.e-10));
        vec2 delta=q-prev-u*v;
        float ds=dot(delta,delta);
        if(ds<best){best=ds;s=t+.1*(u-1.);}
        prev=cur;
    }
    if(best>sq(.014+px))return;
    for(int k=0;k<3;k++){
        vec2 T=A+s*(2.*B+3.*s*C);
        vec2 d=q-s*(A+s*(B+s*C));
        s=sat(s+dot(d,T)/max(.0001,dot(T,T)-dot(d,2.*B+6.*s*C)));
    }
    vec2 T=normalize(A+s*(2.*B+3.*s*C));
    vec2 d=q-s*(A+s*(B+s*C));
    float twist=i*2.42+s*(a-.5)*5.;
    w*=stem?1.-.55*s:(.24+.76*abs(cos(twist)))*(1.-s*s*s*s);
    if(stem&&s>1.-.063/length(A+2.*B))return;
    float cov=1.-smoothstep(w-px*.72,w+px*.72,length(d));
    float shade=(1.-smoothstep(w,w+.006,length(d+.005*light.xy)))*smoothstep(0.,.002,w);
    col*=1.-.51*shade*foliage;
    foliage=max(foliage,cov);
    if(cov<=0.)return;
    float x=clamp(dot(d,vec2(T.y,-T.x))/max(.0001,w),-1.,1.);
    float ang=(stem?.77:.33)*tanh(x*7.)+.79*sin(twist)+.06*sin(16.*s+i);
    vec2 rest=normalize(A+s*(2.*vec2(.79*reach,0.)+3.*s*C));
    vec3 restNormal=vec3(rest.y*sin(ang),-rest.x*sin(ang),cos(ang));
    vec3 N=vec3(T.y*sin(ang),-T.x*sin(ang),cos(ang));
    float dry=max(old,smoothstep(.71+.22*a,1.,s));
    vec3 c=mix(vec3(.025,.107,.041),vec3(.29,.425,.043),h(i+38.));
    c=mix(c,vec3(.39,.21,.057),dry);
    c*=.91+.17*n(vec2(x*7.,s*12.)+i)+.32*exp(-sq(x*10.))+.29*smoothstep(.76,1.,abs(x));
    float sun=smoothstep(.115,.57,p.y+.23*abs(p.x)-.19*p.x+.13*front);
    sun*=.59+.49*smoothstep(.2,.73,n(vec2(i,s*6.)));
    c=mix(vec3(.096,.043,.018)*(.5+e),c,smoothstep(.012,.185,s));
    c*=.87+.23*n(vec2(x*14.+i,s*23.));

    float nl=dot(light,N);
    c*=vec3(.11,.15,.17)+sun*(max(0.,nl)+vec3(1.,.87,.43)*(.23+.82*max(0.,-nl)));
    c+=.095*sun*pow(max(0.,dot(N,normalize(light+vec3(0,0,1)))),27.);
    col=mix(col,diagnostic(c,restNormal,load),cov);
}
void main(){
    float span=uCamMode==1?.455:1.;
    px=span/uResolution.y;
    p=(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?vec2(.06,.706):vec2(0,.49));
    clockT=mod(uTime,3.);
    phase=TAU*clockT/3.;
    stone=-.512*cos(TAU*min(clockT/1.82,1.));
    light=normalize(uLightMode==3?vec3(-.2,.54,-1):uLightMode==2?vec3(-1,.13,.12):vec3(-.82,.67,.32));
    marsh(); foliage=0.;
    for(int i=0;i<168;i++)blade(float(i));
    pebble(); turf();
    col=pow(acesToneMap(max(col,.004)),vec3(.45455));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}

#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-10-liquid-sheet-breaking-into-ligaments
// Two colliding jets spread into a backlit sheet, retracting rims and spray.
// uResolution: framebuffer dimensions in pixels. Optional uTime: seconds (default 0).
precision highp float;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
precision highp int;
uniform int uLightMode, uCamMode;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
const float T=6.283185307;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float join(float x,float y,float k){
    return min(x,y)-.25*k*sq(max(0.,1.-abs(x-y)/k));
}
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
vec3 lightbox(vec2 p){
    vec2 q=p-vec2(-.45,-.19);
    if(uLightMode==2)q.x+=.76;
    if(uLightMode==3)q*=.67;
    return vec3(.004,.011,.023)+vec3(.36,.64,.76)*exp(-2.1*q.x*q.x-3.45*q.y*q.y)
        +vec3(.15,.091,.05)*bell((p.x-1.05+.23*p.y)*2.)*bell(p.y+.32);
}
vec3 lamps(vec3 v){
    float x=v.x+.19*v.y;
    return vec3(.018,.026,.04)
        +vec3(7.,10.,14.)*bell((x+.47)/.11)*smoothstep(-.3,.2,v.z)
        +vec3(26.,18.,10.)*bell((v.x-.42*v.y-.68)/.064)
        +vec3(17.)*bell((v.y-.62+.18*v.x)/.092)*smoothstep(-.45,.6,v.x)
        +vec3(.5,.8,1.)*max(0.,v.y);
}
vec3 expose(vec3 x){
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));
}

float heightAt(vec2 p,float t){
    float r=length(p),a=atan(p.x,-p.y+1e-7);
    vec2 uv=vec2(4.2*a+.45*sin(6.*r-t+3.*a),4.*r);
    vec2 adv=vec2(cos(t),sin(t));
    float u=noise2(uv+adv)+.27*noise2(uv*2.9+adv*1.3)+.063*noise2(uv*7.+adv);
    float wave=22.*r-5.*t+4.*u+1.3*sin(a*6.+r*3.);
    return (.049*u+.008*sin(wave)+.002*sin(2.*wave+3.*a))*smoothstep(.03,.69,r)
        +.052*r*sin(4.*a+.54*sin(5.*r-t))+.025*bell(r/.076);
}
float lip(float a,float t){
    return 1.045+.065*sin(a*4.-t)+.052*sin(9.*a+2.*t)+.024*sin(21.*a-t)+.087*a;
}
vec2 field(vec2 uv){
    vec2 p=uv-vec2(-.045,.69);
    float f=fract(uTime/3.),t=T*f;
    float r=length(p),a=atan(p.x,-p.y+1e-7);
    float rim=lip(a,t);
    float side=(abs(a)-1.32+.32*r+.033*sin(t-6.*r))*max(.04,r);
    float film=-join(rim-r,-side,.16);
    // Material coordinates, five rows pass through the field per cycle.
    vec2 st=vec2(a*5.4,(r-1.5*f)*3.3333333);
    float aperture=2.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 cell=floor(st)+vec2(i,j),id=vec2(cell.x,mod(cell.y,5.));
        vec2 c=cell+.15+.70*vec2(hash(id+17.),hash(id+4.));
        float age=(c.y-st.y)*.30+r-.405-.34*hash(id+8.);
        vec2 z=(st-c)*vec2(max(.08,r)/5.4,.30);
        z.x+=z.y*.36*sin(id.x*13.+id.y);
        float hole=length(z*vec2(1.,.74))-age*(.126+.194*hash(id-3.));
        aperture=join(aperture,hole,.022);
    }
    film=-join(-film,aperture,.05);
    float jet=sqrt(sq(p.x*.82)+.0003)-p.y*.572;
    jet=abs(jet)-.042-.0018*sin(52.*p.y+5.*t);
    jet=max(jet,-p.y-.052);
    float cord=jet,rad=.042;
    // Release packets recur after 1.5 units of travel. Each central bead
    // takes the fluid from a retracting bridge to its upstream neighbour.
    for(int i=-8;i<=8;i++){
        float k=float(i),h=hash(vec2(k,4.)),b=hash(vec2(k,12.));
        float th=k*.110+.070*(h-.5);
        vec2 dir=vec2(sin(th),-cos(th));
        float root=lip(th,t);
        float v=dot(p,dir),s=v-root;
        float reach=.05+.205*b+.037*sin(t+7.*k);
        float pitch=1.5/(4.+floor(3.*h));
        float u=v-1.5*f+2.1*h;
        float id=floor(u/pitch+.5);
        float m=u-id*pitch;
        float j=mod(id,4.+floor(3.*h));
        float seed=hash(vec2(k,j+25.));
        float center=v-m+.29*pitch*(seed-.5);
        float R=.011+.016*hash(vec2(j+4.,k));
        float X=dot(p,vec2(-dir.y,dir.x));
        float bend=.24*sin(th);
        float phase=4.1887902*v-t+k*7.;
        float x=X+bend*sq(max(v-.94,0.))+.021*sin(2.*phase)+.018*sin(phase*3.+k);
        float xx=X+bend*sq(max(center-.94,0.))+.021*sin(2.*phase+8.37758*(center-v))+.018*sin(phase*3.+k+12.56637*(center-v));
        float taper=smoothstep(-.19,.085,s);
        float w=mix(.017+.009*h,.007,taper)+.003*cos(3.*phase+5.);
        float tip=root+reach+.035*sin(16.75516*root-4.*t+28.*k);
        w+=.005*bell((v-tip)/.017);
        float body=length(vec2(x,max(v-tip,0.)))-w;
        body=-join(-body,v-.55,.046);
        float drop=length(vec2(xx,v-center))-R;
        float d=join(body,drop,.032);
        float tail=center-pitch*(.19+.079*seed);
        float sat=length(vec2(x,v-tail))-R*(.12+.32*seed);
        d=join(d,sat,.014);
        d=max(d,.46-v);
        if(d<cord+.012){
            float previous=rad;
            rad=mix(w,R,smoothstep(-.02,.02,body-drop));
            rad=mix(rad,R*(.12+.32*seed),1.-smoothstep(.0,.012,sat-d));
            rad=mix(previous,rad,smoothstep(-.012,.012,cord-d));
            cord=join(cord,d,.012);
        }
    }
    float d=join(film,cord,.046);
    float radius=mix(.014+.011*smoothstep(.55,.95,abs(a)),rad,smoothstep(-.025,.025,film-cord));
    return vec2(d,radius);
}
vec3 draw(vec2 uv,float px){
    float t=T*fract(uTime/3.);
    vec2 p=uv-vec2(-.045,.69);
    vec2 surface=field(uv);
    float d=surface.x,radius=surface.y;
    vec3 bg=lightbox(uv);
    if(d>px)return expose(bg);
    vec2 tap=vec2(.00042,0.);
    vec2 g=vec2(field(uv+tap.xy).x-field(uv-tap.xy).x,field(uv+tap.yx).x-field(uv-tap.yx).x)/(2.*tap.x);
    vec2 e=vec2(.0013,0.);
    vec2 slope=vec2(heightAt(p-e.xy,t)-heightAt(p+e.xy,t),heightAt(p-e.yx,t)-heightAt(p+e.yx,t))/(2.*e.x);
    slope*=smoothstep(-.06,.06,-p.y)*(1.-.92*smoothstep(.86,1.27,length(p)));

    float rho=clamp(1.+d/radius,0.,1.);
    float roll=rho;
    vec3 n=normalize(vec3(g*roll+slope*(1.-rho),sqrt(max(.003,1.-roll*roll))));
    vec3 ref=reflect(vec3(0.,0.,-1.),n);
    float F=.022+.978*pow(max(0.,1.-n.z),5.);
    vec3 trans=lightbox(uv-1.65*n.xy*(.54+.46*rho))*vec3(.62,.85,.93);
    trans*=1.-.93*smoothstep(.46,.87,rho);
    vec3 c=mix(trans,lamps(ref),F)+vec3(.56,.89,1.)*bell((rho-.42)/.13)*smoothstep(-.4,.84,-n.y*2.);
    c=mix(expose(bg),expose(c),1.-smoothstep(-.67*px,.67*px,d));

    return c;
}
void main(){
    float px=2./min(uResolution.x,uResolution.y);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1){uv=uv*.42+vec2(.23,-.31);px*=.42;}
    vec2 e=vec2(.125,.375)*px, b=vec2(-e.y,e.x);
    vec3 c=.25*(draw(uv+e,px)+draw(uv-e,px)+draw(uv+b,px)+draw(uv-b,px));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

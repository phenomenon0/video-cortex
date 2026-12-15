#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-06-satin-stitch-embroidery-following-a-contour
// Turned satin stitch | silk leaves worked on flax.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uCamMode,uLightMode;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359;
const float TAU=6.28318530718;
float sq(float x) { return x*x; }
float hash(vec2 p) {
    vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float pixel() { return 2./max(1.,min(uResolution.x,uResolution.y)); }

mat2 turn(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
float aa(float d,float footprint) { return 1.-smoothstep(-footprint*.55,footprint*.55,d); }
float band(float phase,float footprint) { return cos(phase)*exp(-.11*sq(min(footprint,12.))); }
float px;
vec3 L,H;
float weave(vec2 uv,float fp) {
    vec2 g=uv+.19*vec2(noise(uv*vec2(.61,.12)),noise(uv*vec2(.12,.64)+17.));
    vec2 id=floor(g+.5),f=g-id;
    float parity=1.-2.*mod(id.x+id.y,2.);
    vec2 slub=vec2(noise(vec2(id.x*7.,g.y*.22)),noise(vec2(id.y*5.,g.x*.19)));
    vec2 a=f/(.416+.13*slub);
    vec2 arc=sqrt(max(vec2(0),1.-a*a));
    vec2 h=arc*.52+parity*vec2(1,-1)*.31*cos(PI*f.yx)-.45*smoothstep(.98,1.12,abs(a));
    float warp=smoothstep(-.08,.08,h.x-h.y);
    vec2 light=vec2(L.x,L.y);
    vec2 shade=.38+.43*arc+.21*slub+.32*a*light+.19*parity*vec2(1,-1)*sin(PI*f.yx)*light.yx;
    vec2 cord=4.*f+1.4*g.yx+.36*slub;
    float twist=mix(cos(TAU*cord.y),cos(TAU*cord.x),warp)*exp(-65.*fp*fp);
    float fibre=mix(noise(vec2(f.y*13.+id.y*21.,g.x*2.)),noise(vec2(f.x*13.+id.x*21.,g.y*2.)),warp);
    float fleck=noise(g*4.);
    float value=mix(shade.y,shade.x,warp)*(.62+.41*smoothstep(-.07,.55,max(h.x,h.y))+.14*twist);
    value*=(.67+.42*fibre+.24*fleck)*(.78+.22*smoothstep(.01,.26,abs(h.x-h.y)));
    return mix(value,.76,smoothstep(.29,.85,fp));
}
float stem(float y){return .025+.19*y-.21*y*y;}
void leaf(inout vec3 c,vec2 p,float y,float a,float len,vec3 dye){
    vec2 q=turn(a)*(p-vec2(stem(y),y))/len;
    if(abs(q.x)>.5||q.y<-.2||q.y>1.2)return;
    float count=floor(len*68.);
    // Invert the fan of stitch lines. Their pitch contracts on the inside bend.
    float t=(q.y-.46*q.x)/(1.-.31*q.x);
    float id=clamp(floor(t*count),0.,count-1.);
    float shadow=0.,eye=0.,best=10.,cov=0.;
    vec3 col=c;
    for(int i=-2;i<=2;i++){
        float k=id+float(i);
        if(k<0.||k>=count)continue;
        float r=hash(vec2(k,a)),v=hash(vec2(a,k));
        float b=(k+.5+.11*(v-.5))/count;
        float s=.46-.31*b;
        float mid=(a>.8?.139:.084)*sin(PI*b)-.065*b+.017*sin(TAU*b);
        float w=.24*pow(sin(PI*b),.88)*(.86+.28*b);
        float x=q.x-mid;
        float endD=abs(x)-w-.013*(r-.5)+.003*(v-.5)*sign(x);
        float rad=.607*(1.-.31*q.x)/count;
        float path=x*len;
        float bow=.09*(noise(vec2(k,path*12.))-.5)+.067*sin(path*15.+v*6.);
        float off=(q.y-b-s*q.x)/rad+bow;
        float pinch=smoothstep(-.025,.004,endD);
        off*=1.+.28*pinch;
        float d=(length(vec2(max(endD,0.),off*rad))-rad)*len;
        best=min(best,d);
        vec2 l=turn(a)*L.xy;
        float shadeD=length(vec2(max(0.,endD*len+sign(x)*l.x*.018),off*rad*len+(l.y-s*l.x)*.018))-rad*len;
        shadow=max(shadow,exp(-max(0.,shadeD)*91.)*(1.-smoothstep(2.,2.49,abs(t*count-k-.5))));
        eye=max(eye,exp(-sq((endD-.005)*len/.009)-sq(off*.87)));
        if(d>px)continue;
        float z=sqrt(max(0.,1.-off*off));
        float u=clamp(x/w,-1.,1.);
        float top=sqrt(max(0.,1.-u*u));
        vec2 dir=turn(-a)*normalize(vec2(1,s));
        vec3 T=normalize(vec3(dir,-.41*u/max(.19,top)+.09*(r-.5)));
        float phase=off*1.8+path*(2.+1.6*v)+r+.14*sin(path*16.+k);
        float grain=noise(vec2(path*32.,off*9.+k*24.));
        float footprint=px/(rad*len);
        float ply=band(TAU*phase,10.4*footprint);
        float fibre=band(TAU*(phase*3.4+.24*sin(phase*TAU)+v),34.*footprint);
        float streak=noise(vec2(phase*8.,path*19.));
        float tilt=dot(H,T)+.032*ply+.085*(streak-.5)+.042*(grain-.5);
        float spec=exp(-sq(tilt/.126))+.36*exp(-sq(tilt/.32));
        float side=dot(L.xy,vec2(-dir.y,dir.x));
        float body=.38+.46*top-.32*u*dot(L.xy,dir)+.16*side*off;
        vec3 silk=dye*body*(.69+.29*b+.17*noise(vec2(k*.22,a)))+mix(dye,vec3(.84,.68,.52),.56)*spec*(.12+.4*z)*(.5+streak);
        silk*=(.49+.40*z+.22*ply+.12*fibre+.26*grain)*(.73+.40*r)*(.39+.61*smoothstep(-.006,.024,-endD));
        col=mix(col,silk,aa(d,px));
        cov=max(cov,aa(d,px));
    }
    c=col*(1.-(1.-cov)*(.21*exp(-max(0.,best)*82.)+.37*shadow+.47*eye));
}
// Narkowicz filmic fit
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
vec3 sampleCloth(vec2 frag){
    float time=TAU*fract(uTime/3.);
    px=pixel()*(uCamMode==1?.4:1.);
    vec2 p=turn(-.38)*(frag-.5*uResolution)*px+vec2(0,-.03);
    if(uCamMode==1)p+=vec2(.46,.16);
    p+=.014*sin(p.yx*4.+sin(p*3.))+.002*sin(p.yx*16.);
    L=normalize(vec3(-.15+.95*cos(time),.38+.72*sin(time),1.13));
    if(uLightMode==2)L=normalize(vec3(-1,.2+.36*sin(time),.15));
    if(uLightMode==3)L=normalize(vec3(.2+.47*cos(time),1,-.2));
    H=normalize(L+vec3(-.32*p,0.)+vec3(0,0,1));
    vec3 c=vec3(.034,.065,.072)*weave(p*57.,px*57.)*max(.4,1.25-.26*dot(p,p))*(.77+.42*noise(p*4.)+.1*noise(p*40.));
    float fold=sin(4.*p.x+2.*p.y+sin(4.*p.y))+.48*sin(8.*p.y-2.*p.x);
    c*=.88+.21*fold*L.x+.14*L.y*cos(4.*p.y)-.11*p.x;
    float dx=p.x-stem(p.y);
    // Half-overlapping stem stitches, laid from the foot towards the last leaf.
    float stepY=.042;
    float index=floor((p.y+.81)/stepY);
    for(int i=-1;i<=1;i++){
        float k=index+float(i);
        if(k<0.||k>26.)continue;
        float f=(p.y+.81)/stepY-k-.5;
        float r=hash(vec2(4.,k));
        float h=(dx+.010*f+.003*(r-.5)+.001*sin(5.*f+k))/.011;
        float rr=length(vec2(h,3.2*max(0.,abs(f)-.65)));
        float d=.011*(rr-1.);
        c*=1.-.42*exp(-max(d,0.)*143.)*(1.-smoothstep(.93,1.49,abs(f)));
        float arc=sqrt(max(0.,1.-rr*rr));
        float twist=band(13.*h+5.*f+6.*r,px*1180.);
        float yarn=noise(vec2(h*8.+f*3.,k*7.+f*3.));
        vec3 floss=vec3(.121,.129,.037)*(.45+.72*arc+.35*h*L.x+.22*twist)*(.76+.37*r)
                +vec3(.15,.14,.064)*arc*exp(-sq(2.*(h-.48*L.x)+.3*twist));
        c=mix(c,floss*(.54+.82*yarn+.18*twist)*(1.-.69*f*f),aa(d,px));
    }
    leaf(c,p,-.51,-.97,.92,vec3(.32,.036,.024));
    leaf(c,p,-.09,.97,1.04,vec3(.56,.172,.036));
    leaf(c,p,.30,-.56,.75,vec3(.43,.089,.023));
    c*=max(.33,.98-.16*dot(p,p));
    c=film(max(vec3(.002),c));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return c;
}
void main(){
    vec2 p=gl_FragCoord.xy;
    vec3 c=sampleCloth(p+vec2(-.32,-.12))+sampleCloth(p+vec2(.12,-.32))
          +sampleCloth(p+vec2(.32,.12))+sampleCloth(p+vec2(-.12,.32));
    fragColor=vec4(c*.25,1.);
}

#version 300 es
// Sea-urchin spine sockets
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-08-sea-urchin-spine-sockets
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359, TAU=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}


float rand(vec2 cell){
    uvec2 k=uvec2(ivec2(cell)); uint h=k.x*1597334677u+k.y*3812015801u+1136930381u;
    h=(h^(h>>16u))*2246822519u;return float(h^(h>>13u))/4294967295.;
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(rand(i),rand(i+vec2(1,0)),f.x),mix(rand(i+vec2(0,1)),rand(i+1.),f.x),f.y);
}
float grain(vec2 p){return .52*noise2(p)+.30*noise2(3.7*p)+.18*noise2(12.6*p);}
vec2 screen(){return (2.*gl_FragCoord.xy-uResolution)/min(uResolution.y,.95*uResolution.x);}
float pixel(){return 2./min(uResolution.y,.95*uResolution.x);}
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
const vec3 axes=vec3(1.,.984,.745);
float bell(float x){return exp(-x*x);}
// Five interambulacra, each with two staggered columns. Log-tangent
// latitude keeps circumferential and meridional spacing comparable.
vec4 relief(vec3 d){
    float a=atan(d.y,d.x+1e-8), s=max(.001,length(d.xy));
    float t=acos(clamp(d.z,-1.,1.));
    float u=fract(a*5./TAU+.5+.021*sin(4.*t)+.009*sin(7.*t+5.*a))-.5;
    float x=abs(u);
    float f=log((1.-clamp(d.z,-.99999,.99999))/s);
    float row=2.13*f+.64+.42*step(0.,u)+.035*sin(10.*a+3.*t);
    vec2 v=vec2((x-.19)*1.25664,(fract(row)-.5)*.47*sqrt(1.-.445*s*s));
    float radius=.155+.017*abs(d.z);
    float r=length(v)/radius;
    float ang=atan(v.y,v.x+1e-7);
    float k=ang*18./TAU+.19*sin(ang*3.+row);
    float wear=noise2(v*36.+floor(row)*3.);
    float b=length(vec2(r-.926-.045*(wear-.5),(fract(k)-.5)*.324));
    float bead=bell(b/(.08+.037*wear));
    float boss=bell(r/.419), head=1.-smoothstep(.085,.216,r), pit=bell(r/.063);
    float collar=bell((r-.26)/.052)*(.78+.22*cos(19.*ang));
    vec2 grid=vec2(x*41.,f*28.);
    grid.x+=.5*mod(floor(grid.y),2.);
    vec2 seed=floor(grid);
    vec2 jitter=vec2(rand(seed),rand(seed+17.))-.5;
    float tiny=length(fract(grid)-.5+.29*jitter);
    float small=(1.-smoothstep(.04,.305+.086*jitter.x,tiny))*(.42+.67*rand(seed-5.))
               *smoothstep(1.02,1.2,r)*(1.-smoothstep(.345,.38,x))
               *smoothstep(0.,.017,x)*smoothstep(.014,.05,abs(fract(row+.5)-.5));
    float seam=bell((abs(fract(row)-.5)-.5)/.013)*(1.-smoothstep(.327,.378,x));
    seam+=bell(u/.005)+bell((x-.38)/.006);
    float tube=length(vec2(abs(x-.411)-.014,(fract(f*17.+.22*step(0.,u)+x*3.)-.5)*.043));
    float holes=bell(tube/.009)*smoothstep(.365,.39,x);
    float minor=bell((x-.465)/.014)*bell((fract(f*12.+.5*step(0.,u))-.5)/.25);
    float h=.046*boss+.023*head+.007*collar+.005*small-.021*pit-.011*bell((r-.65)/.23)+.015*bead-.003*seam-.015*holes+.014*minor;
    float disc=t+.003*cos(5.*a)+.002*sin(9.*a)+.002*cos(13.*a);
    float ap=bell((disc-.18)/.022)*bell((fract(5.*a/TAU+.5)-.5)/.067);
    float rim=bell((disc-.113)/.017);
    float cap=smoothstep(.215,.308,t)*smoothstep(-.96,-.89,d.z);
    float opening=1.-smoothstep(.066,.111,disc);
    float sut=bell((abs(fract(5.*a/TAU+.5)-.5)-.5)/.024)*smoothstep(.12,.142,t);
    float top=.006*rim-.004*sut+.005*bell((disc-.159)/.011)*bell((fract(23.*a/TAU)-.5)/.29)-.017*ap-.052*opening-.004*bell((disc-.225)/.006);
    return vec4(mix(top*step(0.,d.z),h*s,cap),cap*(boss+.65*collar+.41*small+head+bead+.84*minor)+rim,cap*(holes+pit+.24*seam)+ap+opening,cap*bell((r-.61)/.28));
}
float field(vec3 p){
    vec3 q=p/axes;
    float d=length(q);
    if(d>1.26)return (d-1.09)*.74;
    return (d-1.-mix(relief(q/max(.001,d)).x,.09,smoothstep(1.16,1.26,d)))*.74;
}
vec3 normalAt(vec3 p,float e){
    vec3 x=vec3(e,0.,0.);
    return normalize(vec3(field(p+x)-field(p-x),field(p+x.yxz)-field(p-x.yxz),field(p+x.zyx)-field(p-x.zyx)));
}
// Clearance / travel penumbra estimate after Inigo Quilez, as in the original.
float visibility(vec3 p,vec3 l){
    float t=.006,k=1.;
    for(int i=0;i<38;i++){
        float h=field(p+l*t);
        k=min(k,6.*h/t);
        if(k<.01||t>3.4)break;
        t+=max(.003,h*.78);
    }
    return smoothstep(0.,1.,k);
}
// Narkowicz filmic fit
vec3 displayRGB(vec3 x){
    x=max(x,vec3(.001));
    return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
float mineral(vec3 x){
    vec2 st=x.xy+floor(x.z)*vec2(73.,147.);
    float z=fract(x.z);
    return mix(noise2(st),noise2(st+vec2(73.,147.)),z*z*(3.-2.*z));
}
vec3 scene(vec2 uv,vec3 l){
    vec3 view=normalize(vec3(.38,-1.,1.12));
    vec3 right=normalize(cross(vec3(0,0,1),view)),up=cross(view,right);
    bool close=uCamMode==1;
    vec3 o=(close?vec3(.13,-.62,.57):vec3(0))+(close?.36:1.08)*(uv.x*right+uv.y*up);
    vec3 q=o/axes,w=view/axes;
    float m=-dot(q,w)/dot(w,w);
    vec3 delta=q+m*w;
    float disc=1.10*1.10-dot(delta,delta);
    vec3 p=o-view*((o.z+.745)/view.z);
    bool hit=false;
    if(disc>0.){
        float span=sqrt(disc/dot(w,w)), t=span,prev=span;
        for(int i=0;i<155;i++){
            vec3 pt=o+view*(m+t);
            float h=field(pt);
            if(h<.00017){
                if(h<0.){
                    float lo=t,hi=prev;
                    for(int j=0;j<5;j++){
                        float mid=(lo+hi)*.5;
                        if(field(o+view*(m+mid))<0.)lo=mid;else hi=mid;
                    }
                    pt=o+view*(m+hi);
                }
                hit=true;p=pt;break;
            }
            prev=t;
            t-=h*.46;
            if(t< -span)break;
        }
    }
    vec3 n,paint;
    float ao,polish=0.;
    if(hit){
        vec3 d=normalize(p/axes);
        vec4 s=relief(d);
        n=normalAt(p,close?.00065:.00145);

        vec3 g=p*225.;
        vec3 bump=vec3(mineral(g),mineral(g.zxy+31.),mineral(g.xyz-17.))-.5;
        n=normalize(n+bump*(.55-.36*sat(s.y)));
        float crust=(.53*mineral(p*6.)+.31*mineral(p*19.)+.16*mineral(p*52.)), chalk=mineral(p*132.);
        paint=mix(vec3(.075,.024,.051),vec3(.61,.32,.28),smoothstep(.17,.95,crust+.23*s.w-.08));
        paint=mix(paint,vec3(.56,.31,.21),s.w*.62);
        polish=smoothstep(.12,.98,s.y);
        paint=mix(paint,vec3(.99,.82,.57),polish);
        float etch=mineral(g.xyz-17.);
        // Patchy residual pigment in the grain between exposed ossicles.
        float pits=smoothstep(.63,.88,mineral(g*1.55));
        paint*=1.-.47*pits*(1.-.75*polish);
        paint*=.59+.48*chalk+.28*etch+.13*mineral(g);
        ao=(1.-.91*sat(s.z))*(1.-.32*s.w)*(.53+.47*sat((p.z+.72)*2.));
        ao*=.66+.34*sat(field(p+n*.032)/.023);
    }else{
        float grit=grain(p.xy*23.);
        paint=vec3(.052,.092,.105)*(.35+.57*grain(p.xy*2.)+.51*grit);
        n=vec3(0,0,1);
        ao=smoothstep(.08,1.47,length(p.xy));
    }
    float sh=visibility(p+n*.002,l);
    float diffuse=max(0.,dot(n,l));
    float spec=pow(sat(dot(n,normalize(l+view))),33.)*(.025+.095*polish);
    vec3 ambient=vec3(.24,.29,.36)*(.65+.35*n.z)+vec3(.128,.061,.043)*max(0.,-n.z);
    vec3 color=ao*(paint*ambient+(paint*diffuse+spec)*sh*vec3(1.12,.99,.79));
    return color;
}
void main(){
    float phase=TAU*fract(uTime/3.);
    float a=3.16+.95*sin(phase-2.51);
    float z=.52+.25*cos(phase-2.51);
    if(uLightMode==2)z=.24;
    if(uLightMode==3){a=1.85+.43*sin(phase);z=.48;}
    vec3 l=normalize(vec3(cos(a),sin(a),z));
    vec2 uv=screen();
    const vec2 taps[4]=vec2[4](vec2(-.36,-.13),vec2(.13,-.36),vec2(.36,.13),vec2(-.13,.36));
    vec3 col=vec3(0);
    for(int i=0;i<4;i++)col+=scene(uv+pixel()*taps[i],l);
    col=displayRGB(.25*col*(1.-.19*dot(uv,uv)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}

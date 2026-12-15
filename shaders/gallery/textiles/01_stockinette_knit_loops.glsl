#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-01-stockinette-knit-loops
// Live stockinette | courses of heathered wool held open by a birch needle.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265;
const float TAU=6.28318531;
vec2 screen(){return (gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.x,uResolution.y));}
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
uniform float uTime;
uniform int uCamMode,uLightMode;
uniform float uOpen;
const float pitch=.68;
const vec3 profile[7]=vec3[7](
vec3(.5,-.53,-.27),vec3(.234,-.486,-.16),vec3(.13,-.306,.165),
vec3(.229,.033,.234),vec3(.378,.32,.12),vec3(.263,.59,-.19),vec3(0,.67,-.26));
// Half a stitch mirrored at the head. Fetch adjacent feet across course boundaries.
vec3 knot(int i,vec2 id){
    if(i==-1){id.x-=1.;i=11;}
    if(i==13){id.x+=1.;i=1;}
    float s=i<6?-1.:1.;
    int k=6-abs(i-6);
    vec3 p=profile[k];
    if(id.y==0.){
        if(k==3)p=vec3(.22,.035,.09+s*.10);
        if(k==4)p=vec3(.29,.46,s*.325);
        if(k==5)p=vec3(.197,.717,s*.227);
        if(k==6)p=vec3(0,.804,0);
        // Allow a small amount of lateral travel along the shaft.
        p.x+=s*smoothstep(.06,.67,p.y)*(.044*sin(2.4*id.x)+.017*cos(1.73*id.x));
    }
    p.x*=s;
    p.xy+=id*vec2(1,pitch);
    float sag=1.-smoothstep(-1.8,.18,p.y);
    p.x+=sag*(.079*sin(p.x*1.36+p.y*.7)+.038*sin(p.y*2.48-p.x));
    p.y+=sag*(.056*cos(p.x*1.8+.32*p.y)+.022*sin(4.*p.x+p.y));
    p.z+=sag*.16*cos(1.54*p.x+.46*p.y);
    return p;
}
vec3 offsetPly(vec3 axis,float angle){
    vec3 sideAxis=normalize(vec3(-axis.y,axis.x,0));
    return .049*(cos(angle)*sideAxis+sin(angle)*cross(axis,sideAxis));
}
vec2 px;
float seed;
float width,z,arc,side,radius,shade;
vec3 N,T,L;
float hairDepth=-2.,coverage=0.,shine;
// Staple hairs leave and rejoin the yarn independently of its three cores.
vec3 fly(vec3 axis,float u,float j){
    float t=u*(.92+.021*j)+j*17.71;
    float lift=2.64+.40*sin(2.14*t+j)+.20*sin(3.48*t)+.64*pow(max(0.,cos(1.73*t)),6.);
    return lift*offsetPly(axis,t+.39*sin(1.14*t+j));
}
void down(vec3 a,vec3 b,float j){
    vec3 v=b-a;
    float f=sat(dot(px-a.xy,v.xy)/max(1e-9,dot(v.xy,v.xy)));
    vec3 p=a+v*f;
    float d=distance(px,p.xy);
    float w=max(.0014,.81*width);
    if(d>w||p.z<hairDepth)return;
    hairDepth=p.z;
    coverage=(1.-smoothstep(0.,w,d))*min(.84,.00152/w);
    shine=.38+.43*sq(sin(4.22*j))+.49*exp(-sq(2.8*dot(normalize(v),normalize(L+vec3(0,0,1)))));
}
// Orthographic capsule depth with a continuous tangent for the fibre coordinates.
void span(vec3 a,vec3 b,float r,float u,float du,float ply,vec3 ta,vec3 tb){
    vec3 v=b-a;
    float ll=max(dot(v.xy,v.xy),1e-9);
    vec2 q=px-a.xy;
    float f=dot(q,v.xy)/ll;
    vec2 sh=q+L.xy*.162;
    float st=sat(dot(sh,v.xy)/ll);
    float penumbra=length(sh-v.xy*st);
    float bound=a.z+st*v.z+r-1.56*max(0.,penumbra-.42*r);
    shade=max(shade,mix(-.70,bound,1.-smoothstep(.8*r,2.45*r,penumbra)));
    if(length(q-v.xy*sat(f))>r)return;
    float d=dot(q,vec2(-v.y,v.x))*inversesqrt(ll);
    f=sat(f+v.z*sqrt(max(0.,(r*r-d*d)/(ll*dot(v,v)))));
    vec2 h=q-f*v.xy;
    float rise=sqrt(max(0.,r*r-dot(h,h)));
    float depth=a.z+v.z*f+rise;
    if(depth<=z)return;
    seed=ply;z=depth;N=normalize(vec3(h,max(.00001,rise)));T=normalize(v);
    radius=r;arc=u+du*f;
    if(r<.16){
        T=normalize(mix(ta,tb,f));
        arc+=dot(N,T)*r*du/max(.12*du,length(v));
        N=normalize(N-.85*T*dot(N,T));
        vec2 transverse=normalize(vec2(-T.y,T.x));
        side=dot(h,transverse)/r;
    }else side=d/r;
}
vec3 sampleLight(){
    float lam=sat(.19+.81*dot(N,L));
    float shadow=smoothstep(-.08,.22,shade-z);
    if(radius==0.)return vec3(.054,.073,.081)*(.85+.21*fb(px*2.))*(.18+.89*smoothstep(.01,1.7,px.y));
    float ang=asin(clamp(side,-.999,.999));
    float spec=pow(sat(dot(N,normalize(L+vec3(0,0,1)))),32.);
    if(radius>.16){
        float grain=fb(vec2(px.x*2.1,ang*39.+sin(px.x*3.)));
        float sheen=exp(-sq((ang-.52)/.103));
        return (.069*sheen+vec3(.52,.235,.084)*(.24+.93*lam)*(.44+.98*grain)+.19*spec)*(1.-.76*shadow);
    }
    float ao=.28+.72*smoothstep(-.24,.40,z);
    vec2 uv=vec2(arc,ang+.52*arc+seed*31.);
    uv.y+=.081*noiseAt(uv*vec2(2.,4.));
    float fibre=(noiseAt(uv*vec2(8.,51.))-.5)*(1.-smoothstep(.004,.015,width));
    fibre+=.45*(noiseAt(uv*vec2(37.,83.))-.5)*(1.-smoothstep(.002,.009,width));
    float coarse=noiseAt(uv*vec2(2.,11.))-.5;
    vec3 dye=vec3(.354,.055,.027)*(.41+1.04*fb(uv*vec2(.82,2.7)));
    float tweed=smoothstep(.63,.89,noiseAt(uv*vec2(2.4,24.)+31.)+.14*fibre);
    dye+=vec3(.114,.062,.035)*tweed;
    float glint=exp(-sq(dot(T,normalize(L+vec3(0,0,1)))*3.));
    if(uLightMode==3)lam+=.8*sq(1.-N.z)+.33*smoothstep(.24,.88,px.y);
    return (dye*(.22+1.12*lam)+.041*glint*lam+.044*sq(1.-N.z)*vec3(1.,.56,.40))*ao*(1.-.69*shadow)*(1.+.86*fibre+.42*coarse);
}
// ACES fit, Krzysztof Narkowicz
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
vec3 render(vec2 jitter){
    // A broad inspection light travels to the opposite rake and back.
    float phase=TAU*fract(uTime/3.);
    L=normalize(vec3(1.18*sin(phase+1.85),.53,.64+.36*cos(phase)));
    if(uLightMode==2)L=normalize(vec3(-1,.25,.095));
    if(uLightMode==3)L=normalize(vec3(.3,1,-.52));
    float scale=uCamMode==1?2.32:5.37;
    width=scale/max(1.,min(uResolution.x,uResolution.y));
    px=rot(-.131)*(screen()*scale+jitter*width)+vec2(.08,uCamMode==1?.03:-1.047);
    if(uLightMode<2)L=normalize(L-vec3(px*.093,0));
    hairDepth=-2.;coverage=0.;z=-.85;radius=0.;shade=-2.;N=vec3(0,0,1);T=vec3(1,0,0);arc=side=0.;
    span(vec3(px.x-1.,.50,0.),vec3(px.x+1.,.50,0.),.18,0.,1.,0.,T,T);
    vec2 cell=floor(px/vec2(1,pitch)+.5);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=vec2(cell.x+float(i),min(cell.y,1.)+float(j));
        if(id.y>0.||abs(px.x-id.x)>1.04)continue;
        vec3 a=knot(-1,id);
        vec3 b=knot(0,id),c=knot(1,id);
        for(int k=0;k<12;k++){
            vec3 d=knot(k+2,id);

            if(length(px-.5*(b.xy+c.xy))<.65){
                vec3 prev=b;
                vec3 tangent=normalize(c-a);
                int count=uCamMode==1?20:10;
                float stepU=1./float(count);
                for(int m=1;m<=count;m++){
                    float t=float(m)*stepU;
                    vec3 cur=b+.5*t*((c-a)+t*((2.*a-5.*b+4.*c-d)+t*(3.*b-a-3.*c+d)));
                    vec3 tt=normalize(c-a+2.*t*(2.*a-5.*b+4.*c-d)+3.*t*t*(3.*b-a-3.*c+d));
                    if(length(px-prev.xy)<.46){
                        float u=float(k)+t+12.*id.x+id.y*65.371;
                        // Compression is concentrated at the two course contacts.
                        float run=6.-abs(float(k)+t-.5*stepU-6.);
                        float pinch=exp(-sq((run-1.66)/.49));
                        if(id.y<0.)pinch+=exp(-sq((run-3.76)/.48));
                        float gauge=.094-.017*pinch+.003*sin(4.5*u);
                        if(length(px-prev.xy)<.274 && prev.z+.30>z){
                            for(int h=0;h<36;h++){
                                float jh=float(h);
                                down(prev+fly(tangent,u-stepU,jh),cur+fly(tt,u,jh),jh);
                            }
                        }
                        for(int l=0;l<3;l++){
                            float angle=u*TAU*5.23/12.+float(l)*TAU/3.+.31*sin(.89*u);
                            float back=angle-TAU*5.23*stepU/12.+.31*(sin(.89*(u-stepU))-sin(.89*u));
                            span(prev+offsetPly(tangent,back),cur+offsetPly(tt,angle),gauge,u-stepU,stepU,float(l),
                                tangent+8.1*offsetPly(tangent,back+PI*.5),
                                tt+8.1*offsetPly(tt,angle+PI*.5));
                        }
                    }
                    tangent=tt;prev=cur;
                }
            }
            a=b;b=c;c=d;
        }
    }
    vec3 result=sampleLight();
    if(hairDepth>z){
        vec3 hue=vec3(.52,.175,.094);
        result=mix(result,hue*shine*(.16+.84*smoothstep(-.25,.39,hairDepth)),coverage);
    }
    vec3 col=film(result*(.58+.78*exp(-.146*sq(px.x+1.3*cos(phase))-.16*sq(px.y+.52)))*(1.-.34*dot(screen(),screen())));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    vec3 a=render(vec2(-.22,.25));
    vec3 b=render(vec2(.22,-.25));
    fragColor=vec4(.5*(a+b),1.);
}

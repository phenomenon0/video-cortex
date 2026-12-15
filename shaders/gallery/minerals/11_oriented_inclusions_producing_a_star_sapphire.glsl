#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-11-oriented-inclusions-producing-a-star-sapphire
// Oriented inclusions producing a star sapphire
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash2(vec2 cell) {
    uvec2 v = uvec2(ivec2(floor(cell)));
    uint n = (v.x * 1597334677u) ^ (v.y * 3812015801u);
    n = (n ^ (n >> 16u)) * 2246822519u;
    return float(n ^ (n >> 13u)) / 4294967296.;
}

float noise2(vec2 p) {
    vec2 cell = floor(p), f = fract(p);
    f = f*f*(3.-2.*f);
    return mix(mix(hash2(cell),hash2(cell+vec2(1,0)),f.x),
               mix(hash2(cell+vec2(0,1)),hash2(cell+1.),f.x), f.y);
}

float cloud(vec2 p) {
    return .52*noise2(p)+.27*noise2(p*2.13+5.)+.14*noise2(p*4.37-9.)+.07*noise2(p*9.17);
}

uniform int uCamMode;
uniform int uLightMode;
uniform float uOpen;
const vec3 R=vec3(1.045,.693,.886);
const float base=.102;

float bell(float x){return exp(-x*x);}
vec2 roots(vec3 p,vec3 d){
    vec3 o=p/R,r=d/R;
    float a=dot(r,r),b=dot(o,r),h=b*b-a*(dot(o,o)-1.);
    return h<0.?vec2(100.,-100.):(-b+vec2(-1.,1.)*sqrt(h))/a;
}
vec3 studio(vec3 r,vec3 l){
    float d=length(r-l);
    vec3 c=vec3(.014,.019,.033)+vec3(.065,.09,.16)*smoothstep(.0,1.,r.y);
    c+=vec3(1.,.95,.86)*(21.*(1.-smoothstep(.033,.051,d))+2.*bell(d/.077)+.42*bell(d/.23));
    float side=abs(r.y+.28*r.z-.41);
    c+=vec3(.78,.87,1.)*smoothstep(.58,.78,-r.x)*bell(side/.092)*bell((r.z+.31)/.48);
    c+=vec3(.25,.22,.19)*smoothstep(.54,.84,r.x)*bell((r.y-.15)/.052)*bell((r.z+.28)/.38);
    return c;
}
vec3 suede(vec2 q,vec3 l){
    vec3 o=vec3(q.x,-base,q.y)/R,d=normalize(l/R);
    float dist=length(o-d*min(0.,dot(o,d)));
    float gap=max(0.,length(o)-1.);
    float blur=.016+.32*gap;
    float lit=smoothstep(1.-blur,1.+blur,dist);
    float grain=noise2(q*286.)-.5;
    float nap=cloud(q*vec2(42.,80.))-.5;
    vec3 c=vec3(.065,.054,.051)*(.83+.36*cloud(q*3.)+.49*grain+.6*nap);
    c*=.33+.67*lit;
    c*=1.-.94*exp(-11.*gap);
    return c*exp(-.28*dot(q+.5*l.xz,q+.5*l.xz));
}
// Finite needles in basal coordinates. Offset individual strands within staggered rows.
float silk(vec2 t,float seed){
    float row=floor(t.y*285.);
    vec2 grid=vec2(t.x*11.+hash2(vec2(row,seed)),t.y*285.);
    vec2 id=floor(grid)+seed;
    vec2 f=fract(grid)-.5;
    float h=hash2(id);
    float width=.17+.105*h;
    return smoothstep(.55,.99,h)*bell((f.y-.23*(hash2(id+7.)-.5))/width)
        *(1.-smoothstep(.03,.12+.35*hash2(id-3.),abs(f.x)));
}
vec3 stone(vec3 p,vec3 ray,vec3 l){
    vec3 n=normalize(p/(R*R));
    vec3 dir=refract(ray,n,1./1.766);
    float end=roots(p,dir).y;
    float t=min(end,(base+p.y)/max(.0001,-dir.y));
    vec3 q=p+dir*t;
    float nv=clamp(dot(n,-ray),0.,1.);
    float nl=max(0.,dot(n,l));
    vec3 h=normalize(-refract(-l,n,1./1.766)-dir);
    vec3 trans=exp(-t*vec3(5.4,3.5,1.24));
    vec3 body=vec3(.003,.006,.022);
    vec3 axisC=normalize(vec3(.067,1.,.239));
    vec3 axisX=normalize(cross(axisC,vec3(0,0,1)));
    vec3 axisZ=cross(axisX,axisC);
    mat3 crystal=transpose(mat3(axisX,axisC,axisZ));
    h=crystal*h;
    float haze=0.,star=0.,threads=0.;
    for(int i=0;i<4;i++){
        float j=float(i);
        vec3 v=crystal*(p+dir*t*(.054+.19*j));
        vec2 a=v.xz+vec2(.16,-.23);
        float sector=max(abs(a.x),abs(a.x)*.5+.8660254*abs(a.y))+.14*v.y;
        float zone=noise2(vec2(sector*18.,.5));
        float density=.19+.83*smoothstep(.27,.82,cloud(v.xz*4.+v.y*2.7)+.36*(zone-.5));
        float pocket=smoothstep(.36,.76,cloud(v.xz*10.+j*8.)+.35*(density-.55));
        haze+=density*.25;
        for(int k=0;k<3;k++){
            float phi=.03+float(k)*1.04719755;
            vec2 axis=vec2(cos(phi),sin(phi));
            vec2 uv=vec2(dot(axis,v.xz),dot(vec2(-axis.y,axis.x),v.xz));
            float bundle=noise2(uv*vec2(13.,69.)+j*17.);
            float fiber=silk(uv,j*14.+float(k))*(.065+1.55*pocket);
            float err=dot(h.xz,axis)+.004*(bundle-.5);
            float beam=bell(err/(.005+.004*j))+.26*bell(err/.036)+.07*bell(err/.095);
            star+=beam*(.19-.039*j)*(.24+.89*density)*(.54+.8*bundle+.94*fiber);
            threads+=fiber*(.061-.013*j)*density;
        }
    }
    body+=vec3(.018,.085,.44)*(.26+nl)*haze*haze*(1.-trans);
    body+=trans*vec3(.018,.15,.52)*(.16+.93*smoothstep(.52,.97,length(q.xz/R.xz)))*haze;
    float depth=smoothstep(0.,.38,p.y+base);
    body*=.09+.91*depth;
    // Diffuse light returned through the curved flank, attenuated by depth.
    body+=vec3(.012,.099,.53)*bell((length(q.xz/R.xz)-.88)/.108)*(.21+haze)*depth*(.5-.45*dot(n,l));
    body+=vec3(.36,.52,.86)*threads*(.15+nl);
    body+=vec3(.79,.9,1.)*star*(.19+.96*nl)*(1.-exp(-18.*t));
    float F=.077+.923*pow(1.-nv,5.);
    vec3 refl=reflect(ray,n);
    vec3 env=studio(refl,l);
    env+=vec3(.48,.61,.85)*bell((refl.x+.82)/.16)*bell((refl.y-.3)/.28)*smoothstep(.19,.39,-refl.z);
    // Narrow reflection of the lit edge of a studio card.
    float edge=abs(refl.x+.86-.12*refl.y);
    env+=vec3(2.,2.4,2.9)*(1.-smoothstep(.009,.028,edge))*smoothstep(.18,.34,-refl.z)*bell((refl.y-.08)/.17);
    env+=vec3(.78,.9,1.1)*bell((refl.y+.27)/.084)*smoothstep(.44,.82,refl.x)*smoothstep(.06,.46,-refl.z);
    return mix(body,env,F)*(.32+.68*smoothstep(0.,.046,p.y+base));
}
vec3 render(vec2 xy){
    float phase=6.2831853*fract(uTime/3.)-2.513274;
    vec3 light=vec3(.48*sin(phase)-.31,1.,-.72+.24*cos(phase));
    if(uLightMode==2)light+=vec3(-.73,-.51,.32);
    if(uLightMode==3)light+=vec3(.38,-.39,-.9);
    vec3 l=normalize(light);
    vec3 view=normalize(vec3(.32,1.,.85)),right=normalize(cross(vec3(0,1,0),view)),up=cross(view,right);
    vec2 screen=(2.*xy-uResolution)/min(uResolution.y,uResolution.x*.80);
    bool macro=uCamMode==1;
    vec3 o=5.2*view+vec3(0,macro?.24:.025,0);
    vec3 ray=normalize(-5.2*view+(right*screen.x+up*screen.y)*(macro?.405:1.04));
    float hit=roots(o,ray).x;
    vec3 p=o+ray*hit;
    if(hit<20. && p.y>=-base)return stone(p,ray,l);
    return suede((o-ray*((o.y+base)/ray.y)).xz,l);
}
void main(){
    vec2 xy=gl_FragCoord.xy,dx=vec2(.23,-.27);
    vec3 c=.5*(render(xy+dx)+render(xy-dx));
    // Narkowicz ACES filmic fit
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),.0003,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(.454545)),1.);
}
